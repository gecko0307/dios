echo "----------------------"
echo "|   DIOS Installer   |"
echo "----------------------"
echo "This script will install the system to disk."
echo "This is not recommended if you are just starting out with DIOS!"
confirm -d n "Continue?"
echo "----------------------"

echo "Available SATA disks:"
disk sata
echo "----------------------"
read -d "${1:-sata0}" DISK "On which disk do you want to install the system?"
if "${DISK}" !startswith "sata" echo "Only SATA disks can be used for installation."
if "${DISK}" !startswith "sata" exit
echo "This will ERASE disk ${DISK}."
confirm -d n "Continue?"
echo "----------------------"

echo "Unmounting ${DISK}..."
umount ${DISK}p1
set -e

echo "Creating a partition table..."
ptable ${DISK} gpt yes

echo "Creating a primary partition ${DISK}p1..."
padd ${DISK} rest esp

echo "Formatting the primary partition ${DISK}p1..."
mkfs ${DISK}p1 DIOS yes

echo "Mounting the primary partition ${DISK}p1..."
mount ${DISK}p1 ${DISK}p1 rw

echo "Installing the system..."
copytree / /mnt/${DISK}p1
rm /mnt/${DISK}p1/install.ss
echo "----------------------"

echo "Installation complete! You can reboot now."
