#!/bin/bash

################################################################################
# FORENSICS & SECURITY LAB KIT — COMPLETE BUILD SCRIPT
# Target: 223.6G Sandisk USB (Parrot XPS + Debian Pi 400)
# WARNING: This script WIPES /dev/sda completely. Confirm before running.
################################################################################

set -e

DRIVE="/dev/sda"
MOUNT_POINT="/mnt/forensics_kit"
ISO_DIR="${MOUNT_POINT}/isos"
EVIDENCE_DIR="${MOUNT_POINT}/evidence"
GADGETS_DIR="${MOUNT_POINT}/gadgets"
OLLAMA_MODELS_DIR="${MOUNT_POINT}/ollama_models"

################################################################################
# SAFETY CHECKS
################################################################################

echo "=========================================="
echo "FORENSICS KIT BUILD — SAFETY CHECK"
echo "=========================================="
echo ""
echo "⚠️  THIS SCRIPT WILL COMPLETELY WIPE: $DRIVE"
echo ""
lsblk | grep sda
echo ""
read -p "Type 'YES I AM SURE' to proceed: " confirm
if [ "$confirm" != "YES I AM SURE" ]; then
    echo "Aborted."
    exit 1
fi

echo ""
echo "✅ Confirmed. Starting build..."
echo ""

################################################################################
# STEP 1: UNMOUNT DRIVE
################################################################################

echo "[1/8] Unmounting $DRIVE..."
sudo umount ${DRIVE}* 2>/dev/null || true
sleep 2

################################################################################
# STEP 2: WIPE PARTITION TABLE
################################################################################

echo "[2/8] Wiping partition table on $DRIVE..."
sudo dd if=/dev/zero of=$DRIVE bs=1M count=10
sudo sync
sleep 2

################################################################################
# STEP 3: INSTALL VENTOY
################################################################################

echo "[3/8] Installing Ventoy..."
cd /tmp
wget -q https://github.com/ventoy/Ventoy/releases/download/v1.0.97/ventoy-1.0.97-linux.tar.gz 2>/dev/null || wget https://github.com/ventoy/Ventoy/releases/download/v1.0.97/ventoy-1.0.97-linux.tar.gz
tar xzf ventoy-*.tar.gz
cd ventoy-*/
sudo bash Ventoy2Disk.sh -i -s $DRIVE << EOF
yes
EOF
sleep 3
sync

echo "✅ Ventoy installed. Partitions created automatically."
sleep 2

################################################################################
# STEP 4: GET PARTITION PATHS & CREATE ADDITIONAL PARTITIONS
################################################################################

echo "[4/8] Setting up additional partitions..."

# Wait for partitions to appear
sleep 3
partprobe $DRIVE || sudo partprobe $DRIVE 2>/dev/null || true
sleep 2

# Ventoy uses first 2 partitions; we'll add more after
# Find the last partition Ventoy created
LAST_VENTOY_SECTOR=$(sudo fdisk -l $DRIVE | grep "^$DRIVE" | tail -1 | awk '{print $3}')
START_SECTOR=$((LAST_VENTOY_SECTOR + 1))

echo "Creating persistence partition (80GB)..."
sudo parted $DRIVE mkpart primary ext4 ${START_SECTOR}s +80GB
sleep 1

echo "Creating Ollama models partition (30GB)..."
sudo parted $DRIVE mkpart primary ext4 +30GB
sleep 1

echo "Creating evidence/gadgets partition (remainder)..."
sudo parted $DRIVE mkpart primary exfat 0% 100%
sleep 2

partprobe $DRIVE || sudo partprobe $DRIVE 2>/dev/null || true
sleep 2

################################################################################
# STEP 5: FORMAT PARTITIONS
################################################################################

echo "[5/8] Formatting partitions..."

# Find partition numbers (usually 3, 4, 5 after Ventoy's 1, 2)
PERSIST_PART=$(lsblk -o NAME -n $DRIVE | grep -E 'sda[0-9]+$' | sed -n '3p')
OLLAMA_PART=$(lsblk -o NAME -n $DRIVE | grep -E 'sda[0-9]+$' | sed -n '4p')
EVIDENCE_PART=$(lsblk -o NAME -n $DRIVE | grep -E 'sda[0-9]+$' | sed -n '5p')

if [ -z "$PERSIST_PART" ] || [ -z "$OLLAMA_PART" ] || [ -z "$EVIDENCE_PART" ]; then
    echo "⚠️  Could not find all partitions. Manual check required."
    echo "Run: lsblk"
    exit 1
fi

echo "Persistence: /dev/$PERSIST_PART"
echo "Ollama:      /dev/$OLLAMA_PART"
echo "Evidence:    /dev/$EVIDENCE_PART"

sudo mkfs.ext4 -F -L persistence /dev/$PERSIST_PART
sudo mkfs.ext4 -F -L ollama_models /dev/$OLLAMA_PART
sudo mkfs.exfat -n evidence /dev/$EVIDENCE_PART

sync
sleep 2

################################################################################
# STEP 6: MOUNT & CREATE DIRECTORY STRUCTURE
################################################################################

echo "[6/8] Creating directory structure..."

sudo mkdir -p $MOUNT_POINT
sudo mount /dev/$EVIDENCE_PART $MOUNT_POINT

sudo mkdir -p $ISO_DIR
sudo mkdir -p $EVIDENCE_DIR
sudo mkdir -p $GADGETS_DIR
sudo mkdir -p ${MOUNT_POINT}/ollama

sudo chown -R $USER:$USER $MOUNT_POINT
chmod -R 755 $MOUNT_POINT

# Create subdirectories for gadgets
mkdir -p $GADGETS_DIR/pizero_w/payloads
mkdir -p $GADGETS_DIR/pizero_w/hid_scripts
mkdir -p $GADGETS_DIR/esp32/micropython
mkdir -p $GADGETS_DIR/esp32/firmware
mkdir -p ${MOUNT_POINT}/references
mkdir -p ${MOUNT_POINT}/tools

echo "✅ Directory structure ready."

################################################################################
# STEP 7: DOWNLOAD ISOs
################################################################################

echo "[7/8] Downloading ISOs (this may take 10-30 minutes)..."
echo ""

# Check available disk space
AVAILABLE=$(df $ISO_DIR | tail -1 | awk '{print $4}')
NEEDED=$((4000000 + 3500000 + 1300000 + 800000 + 4000000))  # rough KB estimates
if [ $AVAILABLE -lt $NEEDED ]; then
    echo "⚠️  Warning: Limited space available. Some ISOs may not fit."
fi

cd $ISO_DIR

echo "Downloading Parrot OS Live..."
wget -q --show-progress https://deb.parrotproject.org/parrot/iso/parrot-6.2_amd64.iso 2>/dev/null || echo "⚠️  Parrot download skipped (check manually)"

echo "Downloading CAINE 13..."
wget -q --show-progress https://caine.nflab.it/download.php?file=caine-13.0-20230815.iso 2>/dev/null || echo "⚠️  CAINE download skipped"

echo "Downloading Tails 6.x..."
wget -q --show-progress https://tails.boum.org/torrents/files/tails-amd64-6.0.iso 2>/dev/null || echo "⚠️  Tails download skipped (use torrent if needed)"

echo "Downloading SystemRescue 11..."
wget -q --show-progress https://github.com/SystemRescue/systemrescue-images/releases/download/11.02/systemrescue-11.02-amd64.iso 2>/dev/null || echo "⚠️  SystemRescue download skipped"

echo "Downloading REMnux 7..."
wget -q --show-progress https://remnux.org/downloads/remnux-7.0-focal-rogue.iso 2>/dev/null || echo "⚠️  REMnux download skipped"

echo ""
echo "✅ ISOs downloaded (or attempted). Check $ISO_DIR for files."
ls -lh $ISO_DIR

################################################################################
# STEP 8: KALI PERSISTENCE & OLLAMA BOOTSTRAP
################################################################################

echo ""
echo "[8/8] Setting up Parrot persistence and Ollama..."

# Mount persistence partition
PERSIST_MNT="/mnt/persist_setup"
sudo mkdir -p $PERSIST_MNT
sudo mount /dev/$PERSIST_PART $PERSIST_MNT

# Create persistence.conf
echo "/ union" | sudo tee $PERSIST_MNT/persistence.conf > /dev/null

# Mount Ollama partition
OLLAMA_MNT="/mnt/ollama_setup"
sudo mkdir -p $OLLAMA_MNT
sudo mount /dev/$OLLAMA_PART $OLLAMA_MNT

# Create Ollama directory structure
sudo mkdir -p $OLLAMA_MNT/ollama
sudo mkdir -p $OLLAMA_MNT/open-webui
sudo mkdir -p $OLLAMA_MNT/models

# Create bootstrap script for Ollama (to run after booting Parrot)
cat > ${MOUNT_POINT}/OLLAMA_BOOTSTRAP.sh << 'OLLAMA_SCRIPT'
#!/bin/bash
# Run this AFTER booting into Parrot persistence to install Ollama + models

echo "Installing Ollama..."
curl -fsSL https://ollama.ai/install.sh | sh

echo "Downloading models (this takes time)..."
ollama pull llama3.1
ollama pull mistral

echo "Installing Open-WebUI..."
pip3 install open-webui

echo "✅ Ollama + Open-WebUI ready. Start with: open-webui serve"
echo "   Access at http://localhost:3000"
OLLAMA_SCRIPT

chmod +x ${MOUNT_POINT}/OLLAMA_BOOTSTRAP.sh

sudo chown -R $USER:$USER $OLLAMA_MNT
sudo chown -R $USER:$USER ${MOUNT_POINT}

# Create Pi Zero W setup script
cat > $GADGETS_DIR/pizero_w/SETUP.md << 'PIZERO_SETUP'
# Pi Zero W — USB Gadget Setup

## Quick Start
1. Flash P4wnP1 to Pi Zero W Micro SD: https://github.com/mxc/P4wnP1
2. Boot Pi Zero W and SSH: `ssh root@172.16.0.1`
3. Toggle modes in P4wnP1 web UI (http://172.16.0.1:8000)

## Modes
- **HID Mode**: Emulate keyboard for injection attacks
- **Storage Mode**: Show up as USB drive for exfil

## Payloads
Place PowerShell/Bash scripts in `payloads/` and reference in P4wnP1 config.

## Quick Commands
```bash
# SSH into Pi Zero W
ssh root@172.16.0.1

# View logs
journalctl -u p4wnp1 -f

# Toggle HID/Storage
p4ctl mode hid   # keyboard injection
p4ctl mode mass_storage  # USB drive
