mkdir work
# static 7zz replaces busybox unzip; 7zz exit code 1 = warnings only (archive still fully extracted), tolerate it like unzip did
7zz x -y -bd -owork/ original.zip || [ "$?" -eq 1 ]
mkdir -p boot/zzz
mkdir -p vbmeta/keys
mkdir output
cp main/avbctl/avbctl vbmeta/
chmod +x vbmeta/avbctl
mv work/vbmeta* vbmeta/keys/vbmeta.img
7zz x -y -bd -oboot/zzz/ magisk.apk || [ "$?" -eq 1 ]
mv main/boot_patch.sh boot/
mv main/sign_avb.sh vbmeta/
git clone https://github.com/TomKing062/vendor_sprd_proprietories-source_packimage.git
cp -a vendor_sprd_proprietories-source_packimage/sign_image/v3/prebuilt/* work/
cp -a main/config work/
if [ -d extra_key ]; then cp -f extra_key/* work/config/; fi
cp vendor_sprd_proprietories-source_packimage/sign_image/v3/sign_image_v3.sh work/
gcc -o work/get-raw-image vendor_sprd_proprietories-source_packimage/sign_image/get-raw-image.c
git clone https://github.com/TomKing062/action_spd_dump_it.git
gcc -o work/chsize_update_sha256 action_spd_dump_it/chsize_update_sha256.c
chmod +x work/*
cd vendor_sprd_proprietories-source_packimage/sign_vbmeta
make
chmod +x generate_sign_script_for_vbmeta
cp generate_sign_script_for_vbmeta ../../vbmeta/keys/
cd ../../vbmeta/keys/
./generate_sign_script_for_vbmeta vbmeta.img
mv sign_vbmeta.sh ../
mv padding.py ../
cd ../..
# rewrite the generated script to use avbctl instead of "python avbtool"
sed -i "s|^python avbtool |./avbctl |" vbmeta/sign_vbmeta.sh
cp work/config/rsa4096_vbmeta.pem vbmeta/
chmod +x vbmeta/*
cd work

# check whether the DHTB header points to a postrom (mPostromOffset > 0, pmagic DHTB/PSHD)
has_postrom() {
    python3 - "$1" <<'PY'
import struct, sys
try:
    with open(sys.argv[1], 'rb') as f:
        data = f.read()
except OSError:
    sys.exit(1)
if len(data) < 0x200:
    sys.exit(1)
magic = struct.unpack_from('<I', data, 0)[0]
postrom_offset = struct.unpack_from('<I', data, 0x58)[0]
if magic != 0x42544844 or postrom_offset == 0 or postrom_offset + 0x200 >= len(data):
    sys.exit(1)
pmagic = struct.unpack_from('<I', data, postrom_offset)[0]
sys.exit(0 if pmagic == 0x42544844 or pmagic == 0x50534844 else 1)
PY
}

if [ -f "splloader.bin" ]; then
    if has_postrom "splloader.bin"; then cp -f splloader.bin spl-ref; fi
    ./get-raw-image "splloader.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv splloader.bin u-boot-spl-16k.bin
    else
        exit 1
    fi
fi

if [ -f "u-boot-spl-16k-sign.bin" ]; then
    if has_postrom "u-boot-spl-16k-sign.bin"; then cp -f u-boot-spl-16k-sign.bin spl-ref; fi
    ./get-raw-image "u-boot-spl-16k-sign.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv u-boot-spl-16k-sign.bin u-boot-spl-16k.bin
    else
        exit 1
    fi
fi

if [ -f "u-boot-spl-16k-emmc-sign.bin" ]; then
    if has_postrom "u-boot-spl-16k-emmc-sign.bin"; then cp -f u-boot-spl-16k-emmc-sign.bin spl-ref-emmc; fi
    ./get-raw-image "u-boot-spl-16k-emmc-sign.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv u-boot-spl-16k-emmc-sign.bin u-boot-spl-16k-emmc.bin
    else
        exit 1
    fi
fi

if [ -f "u-boot-spl-16k-ufs-sign.bin" ]; then
    if has_postrom "u-boot-spl-16k-ufs-sign.bin"; then cp -f u-boot-spl-16k-ufs-sign.bin spl-ref-ufs; fi
    ./get-raw-image "u-boot-spl-16k-ufs-sign.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv u-boot-spl-16k-ufs-sign.bin u-boot-spl-16k-ufs.bin
    else
        exit 1
    fi
fi

if [ -f "uboot.bin" ]; then
    ./get-raw-image "uboot.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv uboot.bin u-boot.bin
    else
        exit 1
    fi
fi

if [ -f "sml.bin" ]; then
    ./get-raw-image "sml.bin"
    RETVAL=$?
    if [ $RETVAL -ne 0 ]; then
        exit 1
    fi
fi

if [ -f "tos.bin" ]; then
    ./get-raw-image "tos.bin"
    RETVAL=$?
    if [ $RETVAL -ne 0 ]; then
        exit 1
    fi
elif [ -f "trustos.bin" ]; then
    ./get-raw-image "trustos.bin"
    RETVAL=$?
    if [ $RETVAL -eq 0 ]; then
        mv "trustos.bin" "tos.bin"
    else
        exit 1
    fi
fi

./get-raw-image "teecfg.bin"
RETVAL=$?
if [ $RETVAL -ne 0 ]; then
    rm teecfg.bin
fi

cd ..

mv work/init_boot* boot/boot.img
RETVAL=$?
if [ $RETVAL -eq 0 ]; then
    cp work/config/rsa4096_init_boot.pem vbmeta/rsa4096_init_boot.pem
    cp -f work/config/rsa4096_init_boot_pub.bin vbmeta/keys/rsa4096_init_boot_pub.bin
    cd boot
    ./boot_patch.sh
    cd ../vbmeta
    ./sign_avb.sh init_boot ../boot/boot.img ../boot/patched.img
    cp ../boot/patched.img ../output/init_boot.img
    cd ..
fi

mv work/boot* boot/boot_real.img
RETVAL=$?
if [ $RETVAL -eq 0 ]; then
    cp work/config/rsa4096_boot.pem vbmeta/rsa4096_boot.pem
    cp -f work/config/rsa4096_boot_pub.bin vbmeta/keys/rsa4096_boot_pub.bin
    if [ -f output/init_boot.img ]; then
        cd vbmeta
        ./sign_avb.sh boot ../boot/boot_real.img ../boot/boot_real.img
        cp ../boot/boot_real.img ../output/boot.img
    else
        cd boot
	cp -f boot_real.img boot.img
        ./boot_patch.sh
        cd ../vbmeta
        ./sign_avb.sh boot ../boot/boot.img ../boot/patched.img
        cp ../boot/patched.img ../output/boot.img
    fi
    cd ..
fi

mkdir dtbo
mv work/dtbo* dtbo/dtbo.img
RETVAL=$?
if [ $RETVAL -eq 0 ]; then
    cp work/config/rsa4096_boot.pem vbmeta/rsa4096_dtbo.pem
    cp -f work/config/rsa4096_boot_pub.bin vbmeta/keys/rsa4096_dtbo_pub.bin
    cd vbmeta
    ./sign_avb.sh dtbo ../dtbo/dtbo.img ../dtbo/dtbo.img
    cp ../dtbo/dtbo.img ../output/dtbo.img
    cd ..
fi

mkdir dtb
mv work/dtb* dtb/dtb.img
RETVAL=$?
if [ $RETVAL -eq 0 ]; then
    cp work/config/rsa4096_boot.pem vbmeta/rsa4096_dtb.pem
    cp -f work/config/rsa4096_boot_pub.bin vbmeta/keys/rsa4096_dtb_pub.bin
    cd vbmeta
    ./sign_avb.sh dtb ../dtb/dtb.img ../dtb/dtb.img
    cp ../dtb/dtb.img ../output/dtb.img
    cd ..
fi

mkdir recovery
mv work/recovery* recovery/recovery.img
RETVAL=$?
if [ $RETVAL -eq 0 ]; then
    cp work/config/rsa4096_recovery.pem vbmeta/
    cp -f work/config/rsa4096_recovery_pub.bin vbmeta/keys/
    cd vbmeta
    ./sign_avb.sh recovery ../recovery/recovery.img ../recovery/recovery.img
    cp ../recovery/recovery.img ../output/recovery.img
    cd ..
fi

cd vbmeta
./sign_vbmeta.sh
python3 padding.py
cp vbmeta-sign-custom.img ../output/vbmeta.img

cd ../work
./sign_image_v3.sh

# spl-ref keeps the original DHTB header and postrom; overwrite everything after
# 0x200 with the re-signed spl, then fix sizes and hashes with chsize_update_sha256
for pair in "spl-ref:u-boot-spl-16k-sign.bin" "spl-ref-emmc:u-boot-spl-16k-emmc-sign.bin" "spl-ref-ufs:u-boot-spl-16k-ufs-sign.bin"; do
    ref="${pair%%:*}"
    resign="${pair##*:}"
    if [ -f "$ref" ] && [ -f "$resign" ]; then
        dd if="$resign" of="$ref" bs=512 skip=1 seek=1 conv=notrunc
        ./chsize_update_sha256 "$ref"
        mv -f "$ref" "$resign"
    fi
done

for f in *-sign.bin; do
    [ -f "$f" ] || continue
    case "$f" in
        u-boot-spl-16k-sign.bin) out="splloader.bin" ;;
        u-boot-spl-16k-emmc-sign.bin) out="splloader-emmc.bin" ;;
        u-boot-spl-16k-ufs-sign.bin) out="splloader-ufs.bin" ;;
        u-boot-sign.bin) out="uboot.bin" ;;
        tos-sign.bin) out="trustos.bin" ;;
        *-sign.bin) out="${f%-sign.bin}.bin" ;;
    esac
    cp -f "$f" "../output/$out"
done
cd ..
zip -r -v resigned.zip output
