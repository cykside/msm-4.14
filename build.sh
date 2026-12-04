#!/bin/bash
#
# Compile script for FSociety kernel
# Copyright (C) 2020-2021 Adithya R.

set -euo pipefail

trap 'printf "\nInterrupted.\n"; exit 1' INT

WD="$(pwd)"
ZIPNAME="FSociety-Uclamp-surya-$(date '+%Y%m%d-%H%M').zip"
DEFCONFIG="surya_defconfig"

GCC64_DIR="$WD/tc/gcc-arm64"
GCC32_DIR="$WD/tc/gcc-arm"
GCC_RELEASES_API="https://api.github.com/repos/mvaisakh/gcc-build/releases/latest"
GCC_DOWNLOAD_URL="https://github.com/mvaisakh/gcc-build/releases/download"
CLANG17_DIR="$WD/tc/aosp-clang17"
CLANG17_URL="https://github.com/halogenOS/android_prebuilts_clang_host_linux-x86_clang-r487747c"
CLANG17_BRANCH="XOS-13.0"
SANDBOX_CLANG17="false"

for arg in "$@"; do
	if [[ $arg == --sandbox-clang17 ]]; then
		SANDBOX_CLANG17="true"
		break
	fi
done

GCC_TAG=""
if [[ $SANDBOX_CLANG17 == "false" ]]; then
	GCC_TAG="$(curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "$GCC_RELEASES_API" 2>/dev/null | grep -m1 '"tag_name"' | cut -d'"' -f4 || true)"
fi

AK3_DIR="$WD/AnyKernel3"
AK3_URL="https://github.com/rd-stuffs/AnyKernel3"

if git rev-parse --is-inside-work-tree &>/dev/null; then
	SHA=$(git rev-parse --verify HEAD)
	ZIPNAME="${ZIPNAME::-4}-${SHA:0:8}.zip"
fi

if [[ $SANDBOX_CLANG17 == "false" ]] && [ -d "$GCC64_DIR" ] && [ -d "$GCC32_DIR" ]; then
	if [ -n "$GCC_TAG" ]; then
		GCC_INSTALLED_TAG=""
		if [ -f "$GCC64_DIR/.eva_tag" ]; then
			GCC_INSTALLED_TAG=$(cat "$GCC64_DIR/.eva_tag")
		fi

		if [[ "$GCC_INSTALLED_TAG" != "$GCC_TAG" ]]; then
			printf "Eva GCC update available (%s). Update? [y/N] " "$GCC_TAG"
			read -r GCC_UPDATE
			if [[ ${GCC_UPDATE,,} == y ]]; then
				rm -rf "$GCC64_DIR" "$GCC32_DIR"
			fi
		fi
	fi
fi

if [[ $SANDBOX_CLANG17 == "false" ]] && { [ ! -d "$GCC64_DIR" ] || [ ! -d "$GCC32_DIR" ]; }; then
	if [ -z "$GCC_TAG" ]; then
		printf "No internet connection and toolchain is missing, aborting.\n"
		exit 1
	fi
	if [ ! -d "$GCC64_DIR" ]; then
		printf "Downloading Eva GCC arm64 (%s)...\n" "$GCC_TAG"
		mkdir -p "$GCC64_DIR"
		curl -fL# "$GCC_DOWNLOAD_URL/$GCC_TAG/eva-gcc-arm64-$GCC_TAG.xz" |
			tar xf - --strip-components=1 -C "$GCC64_DIR"
		echo "$GCC_TAG" > "$GCC64_DIR/.eva_tag"
	fi

	if [ ! -d "$GCC32_DIR" ]; then
		printf "Downloading Eva GCC arm (%s)...\n" "$GCC_TAG"
		mkdir -p "$GCC32_DIR"
		curl -fL# "$GCC_DOWNLOAD_URL/$GCC_TAG/eva-gcc-arm-$GCC_TAG.xz" |
			tar xf - --strip-components=1 -C "$GCC32_DIR"
		echo "$GCC_TAG" > "$GCC32_DIR/.eva_tag"
	fi
fi

if [ ! -d "$AK3_DIR" ]; then
	printf "Cloning AnyKernel3 to %s...\n" "$AK3_DIR"
	git clone --depth=1 -b FSociety "$AK3_URL" "$AK3_DIR"
fi

if [[ $SANDBOX_CLANG17 == "true" ]]; then
	if [ ! -x "$CLANG17_DIR/bin/clang" ]; then
		printf "Installing AOSP Clang 17 for the local sandbox...\n"
		rm -rf "$CLANG17_DIR"
		git clone --depth=1 -b "$CLANG17_BRANCH" "$CLANG17_URL" "$CLANG17_DIR"
	fi

	KBUILD_COMPILER_STRING="$("$CLANG17_DIR/bin/clang" --version | head -n1)"
	if [[ $KBUILD_COMPILER_STRING != *"clang version 17."* ]]; then
		printf "Expected AOSP Clang 17, found: %s\n" "$KBUILD_COMPILER_STRING"
		exit 1
	fi
	PATH="$WD/tools/sandbox:$CLANG17_DIR/bin:$PATH"

	MAKE=(
		make
		CC="clang"
		LD="ld.lld"
		AR="llvm-ar"
		AS="clang"
		NM="llvm-nm"
		OBJDUMP="llvm-objdump"
		OBJCOPY="llvm-objcopy"
		READELF="llvm-readelf"
		STRIP="llvm-strip"
		LLVM=1
		LLVM_IAS=1
		CRYPTO_CFLAGS="-I/usr/local/include/node"
		CRYPTO_LIBS="/lib/x86_64-linux-gnu/libcrypto.so.3"
	)
else
	KBUILD_COMPILER_STRING="$("$GCC64_DIR/bin/aarch64-elf-gcc" --version | head -n1)"
	PATH="$GCC64_DIR/bin:$GCC32_DIR/bin:$PATH"

	MAKE=(
		make
		CROSS_COMPILE="aarch64-elf-"
		CROSS_COMPILE_COMPAT="arm-eabi-"
		LD="$GCC64_DIR/bin/aarch64-elf-ld"
		AR="aarch64-elf-gcc-ar"
		AS="aarch64-elf-as"
		NM="aarch64-elf-nm"
		OBJDUMP="aarch64-elf-objdump"
		OBJCOPY="aarch64-elf-objcopy"
		CC="aarch64-elf-gcc"
		LLVM=0
		LLVM_IAS=0
	)
fi

export KBUILD_COMPILER_STRING PATH

if [[ ${1:-} == -r || ${1:-} == --regen ]]; then
	"${MAKE[@]}" vendor/surya-stock_defconfig savedefconfig
	cp out/defconfig arch/arm64/configs/vendor/surya-stock_defconfig
	"${MAKE[@]}" $DEFCONFIG savedefconfig
	cp out/defconfig arch/arm64/configs/$DEFCONFIG
	printf "\nSuccessfully regenerated defconfig at %s\n" $DEFCONFIG
	exit
fi

if [[ ${1:-} == -rf || ${1:-} == --regen-full ]]; then
	"${MAKE[@]}" vendor/surya-stock_defconfig
	cp out/.config arch/arm64/configs/vendor/surya-stock_defconfig
	"${MAKE[@]}" $DEFCONFIG
	cp out/.config arch/arm64/configs/$DEFCONFIG
	printf "\nSuccessfully regenerated full defconfig at %s\n" $DEFCONFIG
	exit
fi

CLEAN="false"
LTO="false"
KSU="false"
IMAGES_ONLY="false"

for arg in "$@"; do
	case $arg in
	-c | --clean)
		CLEAN="true"
		;;
	-l | --lto)
		LTO="true"
		;;
	-s | --su)
		KSU="true"
		;;
	-i | --images-only)
		IMAGES_ONLY="true"
		;;
	--sandbox-clang17)
		# Toolchain selection is handled before dependency setup.
		;;
	*)
		printf "Unknown argument: %s\n" "$arg"
		exit 1
		;;
	esac
done

if [[ $CLEAN == "true" ]]; then
	printf "Cleaning output directory...\n"
	rm -rf out
fi

printf "Building surya defconfig...\n"
"${MAKE[@]}" $DEFCONFIG &>/dev/null

if [[ $LTO == "true" ]]; then
	scripts/config --file out/.config -e LTO_GCC
	"${MAKE[@]}" olddefconfig &>/dev/null
fi

if [[ $KSU == "true" ]]; then
	printf "Building KernelSU variant...\n"
	ZIPNAME="${ZIPNAME/FSociety-Uclamp-surya/FSociety-Uclamp-KSU}"
	scripts/config --file out/.config \
		-e KSU \
		-e KSU_TAMPER_SYSCALL_TABLE \
		-d KSU_FEATURE_SULOG \
		-e KSU_THRONE_TRACKER_ALWAYS_THREADED
	"${MAKE[@]}" olddefconfig &>/dev/null
fi

printf "\n"
SECONDS=0
"${MAKE[@]}" -j"$(nproc --all)" 2> >(tee log.txt >&2)
"${MAKE[@]}" headers_install &>/dev/null
BUILD_TIME=$SECONDS

# /proc/config.gz is part of the release's provenance.  Refuse to package a
# kernel if the generated IKCONFIG payload differs from the final .config.
if [ ! -f out/kernel/config_data.gz ]; then
	printf "\nMissing embedded kernel configuration, aborting.\n"
	exit 1
fi
if ! gzip -cd out/kernel/config_data.gz | cmp -s - out/.config; then
	printf "\nEmbedded /proc/config.gz does not match final out/.config, aborting.\n"
	exit 1
fi
if ! grep -qx 'CONFIG_UCLAMP_TASK=y' out/.config || \
	! grep -qx 'CONFIG_UCLAMP_TASK_GROUP=y' out/.config; then
	printf "\nFinal configuration is missing required UCLAMP support, aborting.\n"
	exit 1
fi
if [[ $KSU == "true" ]]; then
	if ! grep -qx 'CONFIG_KSU=y' out/.config; then
		printf "\nKernelSU build lost CONFIG_KSU, aborting.\n"
		exit 1
	fi
elif grep -qx 'CONFIG_KSU=y' out/.config; then
	printf "\nStandard build unexpectedly contains CONFIG_KSU, aborting.\n"
	exit 1
fi

kernel="out/arch/arm64/boot/Image.gz"
dtb="out/arch/arm64/boot/dtb.img"
dtbo="out/arch/arm64/boot/dtbo.img"
dtbo_miui="out/arch/arm64/boot/dtbo-miui.img"

if [ ! -f "$kernel" ] || [ ! -f "$dtb" ] || [ ! -f "$dtbo" ] || [ ! -f "$dtbo_miui" ]; then
	printf "\nMissing build artifacts, aborting.\n"
	exit 1
fi

if [[ $IMAGES_ONLY == "true" ]]; then
	printf "\nImages compiled successfully!\n"
	printf "\nCompleted in %d minute(s) and %d second(s)!\n" $((BUILD_TIME / 60)) $((BUILD_TIME % 60))
	printf "Images: %s\n" "$kernel $dtb $dtbo $dtbo_miui"
	exit 0
fi

printf "\nKernel compiled successfully! Zipping up...\n"
cp "$kernel" "$dtb" "$dtbo" "$dtbo_miui" "$AK3_DIR"
cd "$AK3_DIR"
zip -r9 "../$ZIPNAME" ./* -x .git modules\* patch\* ramdisk\* README.md \*placeholder &>/dev/null
rm -f Image.gz-dtb dtbo.img dtbo-miui.img
cd ..
printf "\nCompleted in %d minute(s) and %d second(s)!\n" $((BUILD_TIME / 60)) $((BUILD_TIME % 60))
printf "Zip: %s\n" "$ZIPNAME"
