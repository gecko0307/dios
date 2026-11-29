umount
ptable sata0 gpt yes
padd sata0 rest esp
mkfs 1 DIOS yes
mount 1 sata0p1 rw
copytree / /mnt/sata0p1
rm /mnt/sata0p1/install.ss
echo Done!
