#!/bin/zsh
# Baut dfu-util für Apple-Chip und Intel ab macOS 13 aus den unveränderten Quellen in diesem Ordner, libusb fest eingebaut
set -e
O="${0:A:h}"; T=$(mktemp -d)
bau() { local c=$1 h=$2 P=$T/$1/aus; mkdir -p $T/$c; cd $T/$c; tar xf $O/dfu-util-0.11.tar.gz; tar xf $O/libusb-1.0.27.tar.bz2
  export CFLAGS="-O2 -arch $c -mmacosx-version-min=13.0" LDFLAGS="-arch $c -mmacosx-version-min=13.0"
  (cd libusb-1.0.27 && ./configure --host=$h --prefix=$P --disable-shared --enable-static && make -j4 install) >libusb.log 2>&1
  (cd dfu-util-0.11 && ./configure --host=$h USB_CFLAGS="-I$P/include/libusb-1.0" USB_LIBS="$P/lib/libusb-1.0.a -framework IOKit -framework CoreFoundation -framework Security -lobjc" && make -j4) >dfu-util.log 2>&1; }
bau arm64 aarch64-apple-darwin & A=$!; bau x86_64 x86_64-apple-darwin & B=$!; wait $A; wait $B
lipo -create $T/arm64/dfu-util-0.11/src/dfu-util $T/x86_64/dfu-util-0.11/src/dfu-util -output $O/dfu-util
