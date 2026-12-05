#!/bin/zsh
# Builds TorrentKit.xcframework: libtorrent (static) + the ObjC wrapper, for iOS device and simulator.
# Consumers see only TorrentKit.h; no Boost/libtorrent headers needed at app build time.
# Needs: Xcode, `brew install cmake boost`. Usage: TorrentKit/build.sh
# Rerun and commit TorrentKit.xcframework whenever anything in TorrentKit/ or the version below changes.
set -euo pipefail
LIBTORRENT_TAG=v2.1.2
HERE=${0:A:h}; OUT=$HERE/.build; SRC=$OUT/libtorrent
if [[ ! -d $SRC ]]; then
  git clone -q --depth 1 --branch $LIBTORRENT_TAG --recurse-submodules --shallow-submodules \
    https://github.com/arvidn/libtorrent.git $SRC
fi
[[ $(git -C $SRC describe --tags) == $LIBTORRENT_TAG ]] || { echo "$SRC is not $LIBTORRENT_TAG; delete it and rerun"; exit 1; }
BOOST=$(brew --prefix boost)
DEFS=(-DBOOST_ASIO_HAS_STD_CHRONO -DBOOST_ASIO_NO_DEPRECATED -DBOOST_EXCEPTION_DISABLE -DBOOST_SYSTEM_USE_UTF8
      -DTORRENT_ABI_VERSION=100 -DTORRENT_USE_RTC=0 -D_FILE_OFFSET_BITS=64 -DTORRENT_HAVE_MMAP=0 -DNDEBUG)

build() { # $1 = sdk (iphoneos|iphonesimulator), $2 = clang target triple
  local dir=$OUT/build-$1
  cmake -S $SRC -B $dir -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=$1 -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_STANDARD=17 \
    -DBoost_ROOT=$BOOST -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
    -DBUILD_SHARED_LIBS=OFF -Ddeprecated-functions=OFF -Dwebtorrent=OFF \
    -DCMAKE_CXX_FLAGS="-I$BOOST/include -DTORRENT_HAVE_MMAP=0 -DNDEBUG" >/dev/null
  cmake --build $dir --config Release -j $(sysctl -n hw.ncpu) >/dev/null
  xcrun -sdk $1 clang++ -c $HERE/TorrentKit.mm -o $dir/TorrentKit.o -target $2 -std=gnu++17 -O2 -fobjc-arc \
    -fvisibility=hidden -I$HERE/include -I$SRC/include -I$BOOST/include $DEFS
  libtool -static -o $dir/libTorrentKit.a $dir/TorrentKit.o $dir/libtorrent-rasterbar.a
}

build iphoneos arm64-apple-ios26.0
build iphonesimulator arm64-apple-ios26.0-simulator

HDR=$OUT/headers; rm -rf $HDR $HERE/TorrentKit.xcframework; mkdir -p $HDR
cp $HERE/include/TorrentKit.h $HDR/
printf 'module TorrentKit {\n  header "TorrentKit.h"\n  link "c++"\n  link framework "SystemConfiguration"\n  export *\n}\n' > $HDR/module.modulemap
xcodebuild -create-xcframework \
  -library $OUT/build-iphoneos/libTorrentKit.a -headers $HDR \
  -library $OUT/build-iphonesimulator/libTorrentKit.a -headers $HDR \
  -output $HERE/TorrentKit.xcframework
