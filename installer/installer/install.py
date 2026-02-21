from pathlib import Path

from archinstall.default_profiles.minimal import MinimalProfile
from archinstall.lib.disk.device_handler import device_handler
from archinstall.lib.disk.filesystem import FilesystemHandler
from archinstall.lib.installer import Installer
from archinstall.lib.models.device import (
	DeviceModification,
	DiskEncryption,
	DiskLayoutConfiguration,
	DiskLayoutType,
	EncryptionType,
	FilesystemType,
	LvmConfiguration,
	LvmLayoutType,
	LvmVolume,
	LvmVolumeGroup,
	LvmVolumeStatus,
	ModificationStatus,
	PartitionFlag,
	PartitionModification,
	PartitionType,
	Size,
	Unit,
)
from archinstall.lib.models.profile import ProfileConfiguration
from archinstall.lib.models.users import Password, User
from archinstall.lib.profile.profiles_handler import profile_handler

def main():
	# we're creating a new ext4 filesystem installation
	device_path = Path('/dev/sda')

	# get the physical disk device
	device = device_handler.get_device(device_path)

	if not device:
		raise ValueError('No device found for given path')

	# create a new modification for the specific device
	device_modification = DeviceModification(device, wipe=True)

	# create a new boot partition
	boot_partition = PartitionModification(
		status=ModificationStatus.Create,
		type=PartitionType.Primary,
		start=Size(1, Unit.MiB, device.device_info.sector_size),
		length=Size(512, Unit.MiB, device.device_info.sector_size),
		mountpoint=Path('/boot'),
		fs_type=FilesystemType.Fat32,
		flags=[PartitionFlag.BOOT],
	)
	device_modification.add_partition(boot_partition)

	# create a root partition
	root_partition = PartitionModification(
		status=ModificationStatus.Create,
		type=PartitionType.Primary,
		start=Size(513, Unit.MiB, device.device_info.sector_size),
		length=device.device_info.total_size - boot_partition.length,
		mountpoint=None,
		fs_type=None,
		mount_options=[],
	)
	device_modification.add_partition(root_partition)

	# create LVM volumes

	lvm_root_vol = LvmVolume(
		status=LvmVolumeStatus.Create,
		name="root",
		fs_type=FilesystemType.Ext4,
		length=Size(16, Unit.GiB, device.device_info.sector_size),
		mountpoint=Path('/')
	)

	lvm_home_vol = LvmVolume(
		status=LvmVolumeStatus.Create,
		name="home",
		fs_type=FilesystemType.Ext4,
		length=Size(1, Unit.TiB, device.device_info.sector_size),
		mountpoint=Path('/home')
	)

	lvm_cloud_vol = LvmVolume(
		status=LvmVolumeStatus.Create,
		name="cloud",
		fs_type=FilesystemType.Ext4,
		length=Size(512, Unit.GiB, device.device_info.sector_size),
		mountpoint=Path('/media/cloud')
	)

	root_lvm = LvmVolumeGroup(
		name="root_lvm",
		pvs=[root_partition],
		volumes=[lvm_root_vol, lvm_home_vol, lvm_cloud_vol]
	)

	lvm_config = LvmConfiguration(
		config_type=LvmLayoutType.Default,
		vol_groups=[root_lvm]
	)

	# create disk encryption
	disk_encryption = DiskEncryption(
		encryption_password=Password(plaintext='asdf'),
		encryption_type=EncryptionType.LvmOnLuks,
		partitions=[root_partition],
		hsm_device=None,
	)

	disk_config = DiskLayoutConfiguration(
		config_type=DiskLayoutType.Default,
		device_modifications=[device_modification],
		lvm_config=lvm_config,
		disk_encryption=disk_encryption
	)

	# initiate file handler with the disk config and the optional disk encryption config
	fs_handler = FilesystemHandler(disk_config)

	# perform all file operations
	# WARNING: this will potentially format the filesystem and delete all data
	fs_handler.perform_filesystem_operations(show_countdown=False)

	mountpoint = Path('/tmp')

	with Installer(
		mountpoint,
		disk_config,
		kernels=['linux'],
	) as installation:
		installation.mount_ordered_layout()
		installation.minimal_installation(hostname='werdna-test')

	# Optionally, install a profile of choice.
	# In this case, we install a minimal profile that is empty
	profile_config = ProfileConfiguration(MinimalProfile())
	profile_handler.install_profile_config(installation, profile_config)

	user = User('andreworals', Password(plaintext='password'), True)
	installation.create_users(user)
