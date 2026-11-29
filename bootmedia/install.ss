echo "Unmounting sata0p1..."
umount sata0p1

echo "Creating a partition table..."
ptable sata0 gpt yes

echo "Creating a primary partition..."
padd sata0 rest esp

echo "Formatting the primary partition..."
mkfs 0 DIOS yes

echo "Mounting the primary partition..."
mount 0 sata0p1 rw

echo "Copying the system..."
copytree / /mnt/sata0p1
rm /mnt/sata0p1/install.ss

echo "Installation complete!"
