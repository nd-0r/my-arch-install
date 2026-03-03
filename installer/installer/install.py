from pathlib import Path

from archinstall.default_profiles.minimal import MinimalProfile
from archinstall.lib.args import LocaleConfiguration
from archinstall.lib.disk.filesystem import FilesystemHandler
from archinstall.lib.installer import Installer, Bootloader
from archinstall.lib.mirrors import MirrorListHandler, MirrorConfiguration, MirrorRegion
from archinstall.lib.models.device import (
	BDevice,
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
from archinstall.lib.configuration import ConfigurationOutput
from archinstall.lib.pacman.config import PacmanConfig
from archinstall.lib.output import debug, error, info, log, logger, warn
from archinstall.lib.plugins import plugins
from archinstall.lib.models.packages import Repository
from archinstall.lib.menu import AbstractMenu, AbstractSubMenu
from archinstall.lib.menu.menu_helper import MenuItem, MenuItemGroup
from archinstall.tui.curses_menu import SelectMenu, ResultType, Tui

# Probe all devices
from archinstall.lib.disk.device_handler import device_handler

# Parses arguments and initializes the config
from archinstall.lib.installer import arch_config_handler

def select_disk(preset: Path | None = None) -> Path | None:
	devices = list(sorted(map(lambda dev: dev.device_info.path, device_handler.devices)))
	default_device = devices[0]

	items = [MenuItem(str(d), value=d) for d in devices]

	group = MenuItemGroup(items)
	group.set_default_by_value(default_device)
	group.set_focus_by_value(default_device)
	group.set_selected_by_value(preset)

	result = SelectMenu[Path](
		group,
		header='Select which disk to wipe and install onto.',
		allow_skip=False,
		allow_reset=False,
		multi=False,
	).run()

	match result.type_:
		case ResultType.Selection:
			return result.get_value()
	return None

def format_disk(device_path):
	# get the physical disk device
	device = device_handler.get_device(Path(device_path))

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
		# length=device.device_info.total_size - boot_partition.length,
		length=Size(24, Unit.GiB, device.device_info.sector_size),
		mountpoint=None,
		fs_type=FilesystemType.Ext4,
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
		length=Size(3, Unit.GiB, device.device_info.sector_size),
		mountpoint=Path('/home')
	)

	lvm_cloud_vol = LvmVolume(
		status=LvmVolumeStatus.Create,
		name="cloud",
		fs_type=FilesystemType.Ext4,
		length=Size(5, Unit.GiB, device.device_info.sector_size),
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

	return disk_config

def install(disk_config):
	mountpoint = Path('/mnt/target')
	locale_config = LocaleConfiguration.default()
	with Installer(
		mountpoint,
		disk_config,
		kernels=['linux'],
	) as installation:
		installation.mount_ordered_layout()

		# Get best mirrors
		mirror_list_handler = MirrorListHandler()
		mirror_config = MirrorConfiguration(
			mirror_regions=list(
				filter(
					lambda region: region.name == "United States",
					mirror_list_handler.get_mirror_regions()
				)
			)
		)

		# HACK: minimal installation doesn't work with LVM because it expects pacstrap to have already happened.
		lvm = 'lvm2'
		installation._base_packages.append(lvm)
		installation._hooks.insert(installation._hooks.index('filesystems') - 1, lvm)

		if installation._disk_config.lvm_config:
			for vg in installation._disk_config.lvm_config.vol_groups:
				for vol in vg.volumes:
					if vol.fs_type is not None:
						installation._prepare_fs_type(vol.fs_type, vol.mountpoint)

			types = (EncryptionType.LvmOnLuks, EncryptionType.LuksOnLvm)
			if installation._disk_encryption.encryption_type in types:
				installation._prepare_encrypt(lvm)

			if ucode := installation._get_microcode():
				(installation.target / 'boot' / ucode).unlink(missing_ok=True)
				installation._base_packages.append(ucode.stem)
			else:
				warn('Archinstall will not install any ucode.')

		# Set mirrors on host
		installation.set_mirrors(mirror_config, on_target=False)

		# This action takes place on the host system as pacstrap copies over package repository lists.
		pacman_conf = PacmanConfig(installation.target)
		pacman_conf.enable([Repository.Core, Repository.Extra])
		pacman_conf.apply()

		installation.set_vconsole(locale_config)

		installation.pacman.strap(installation._base_packages)
		installation._helper_flags['base-strapped'] = True

		pacman_conf.persist()

		# Set mirrors on target
		installation.set_mirrors(mirror_config, on_target=True)

		installation.enable_periodic_trim()

		installation.set_hostname("werdna-test")

		installation.set_locale(locale_config)
		installation.set_keyboard_language(locale_config.kb_layout)

		# TODO: Use python functions for this
		installation.arch_chroot('chmod 700 /root')

		if not installation.mkinitcpio(['-P']):
			error('Error generating initramfs (continuing anyway)')

		# Add EFI stub bootloader
		installation.add_bootloader(Bootloader.Efistub, uki_enabled=False)

		installation._helper_flags['base'] = True

		# Run registered post-install hooks
		for function in installation.post_base_install:
			info(f'Running post-installation hook: {function}')
			function(installation)

		for plugin in plugins.values():
			if hasattr(plugin, 'on_install'):
				plugin.on_install(installation)
		# END HACK

		# Optionally, install a profile of choice.
		# In this case, we install a minimal profile that is empty
		profile_config = ProfileConfiguration(MinimalProfile())
		profile_handler.install_profile_config(installation, profile_config)

		user = User('andreworals', Password(plaintext='password'), True)
		installation.create_users(user)

def main():
	if arch_config_handler.config.disk_config is None:
		with Tui():
			device = select_disk()
		arch_config_handler.config.disk_config = format_disk(device)
		config = ConfigurationOutput(arch_config_handler.config)
		config.write_debug()
		config.save()

	install(arch_config_handler.config.disk_config)

