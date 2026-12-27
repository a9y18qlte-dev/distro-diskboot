# fish completion for distro-diskboot
# Install to /usr/share/fish/vendor_completions.d/distro-diskboot.fish

set -l __distro_diskboot_commands add remove list detect download deps install-deps loader help version
set -l __distro_diskboot_loaders systemd-boot grub limine refind efistub all
set -l __distro_diskboot_distros auto cachyos arch linuxmint ubuntu fedora
set -l __distro_diskboot_editions desktop handheld latest cinnamon mate xfce live-server kubuntu xubuntu lubuntu ubuntu-mate ubuntu-budgie workstation server xfce lxqt budgie cinnamon mate-compiz sway cosmic soas lxde miraclewm i3 kde-mobile

complete -c distro-diskboot -f

complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a add -d 'Copy or download the ISO and create boot entries'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a remove -d 'Remove the ISO entries and staged files'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a list -d 'List installed ISO entries'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a detect -d 'Detect firmware, ESP and boot loaders'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a download -d 'Download a live ISO into the store'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a deps -d 'Show host package manager and required packages'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a install-deps -d 'Install required packages with the host package manager'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a loader -d 'Install a boot loader'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a help -d 'Show help'
complete -c distro-diskboot -n "not __fish_seen_subcommand_from $__distro_diskboot_commands" \
    -a version -d 'Show the version'

complete -c distro-diskboot -n "__fish_seen_subcommand_from add remove loader install" \
    -a "$__distro_diskboot_loaders"

complete -c distro-diskboot -l distro -x -a "$__distro_diskboot_distros" -d 'Target distro (auto-detected for --iso)'
complete -c distro-diskboot -l edition -x -a "$__distro_diskboot_editions" -d 'Edition / flavor / spin'
complete -c distro-diskboot -l release -x -d 'Release (latest, 27, 24.04, 43, ...)'
complete -c distro-diskboot -l mirror -x -d 'Mirror base URL'
complete -c distro-diskboot -l iso -r -F -d 'Use an existing ISO file'
complete -c distro-diskboot -l download -d 'Download the latest matching ISO'
complete -c distro-diskboot -l tag -x -d 'Entry tag'
complete -c distro-diskboot -l force -d 'Overwrite existing ISO and entries'
complete -c distro-diskboot -l legacy -d 'Add a compatibility-mode entry'
complete -c distro-diskboot -l toram -d 'Load the ISO into RAM (casper)'
complete -c distro-diskboot -l splash -d 'Use quiet splash (casper)'
complete -c distro-diskboot -l with-ucode -d 'Use separate microcode images (archiso)'
complete -c distro-diskboot -l no-copytoram -d 'Do not pass copytoram=auto'
complete -c distro-diskboot -l cow-size -x -d 'Archiso overlay size (default 10G)'
complete -c distro-diskboot -l kernel-params -x -d 'Extra kernel parameters'
complete -c distro-diskboot -l store -r -F -d 'FAT32 partition that holds the ISO'
complete -c distro-diskboot -l esp -r -F -d 'ESP mountpoint'
complete -c distro-diskboot -l boot -r -F -d 'Boot directory'
complete -c distro-diskboot -l install-loader -d 'Install the selected loader'
complete -c distro-diskboot -l no-grub-update -d 'Do not run grub-mkconfig'
complete -c distro-diskboot -l delete-iso -d 'With remove: also delete the ISO'
complete -c distro-diskboot -l timeout -x -d 'Limine menu timeout'
complete -c distro-diskboot -l firmware -x -a 'auto uefi bios' -d 'Firmware mode'
complete -c distro-diskboot -l disk -r -d 'Disk for BIOS installs'
complete -c distro-diskboot -l loader-id -x -d 'Loader and NVRAM label'
complete -c distro-diskboot -l loader -x -a "$__distro_diskboot_loaders" -d 'Boot loader'
complete -c distro-diskboot -l dry-run -d 'Print commands and file contents'
complete -c distro-diskboot -s y -l yes -d 'Do not ask for confirmation'
complete -c distro-diskboot -s v -l verbose -d 'Verbose output'
complete -c distro-diskboot -s q -l quiet -d 'Less output'
complete -c distro-diskboot -l config -r -F -d 'Configuration file'
complete -c distro-diskboot -l no-color -d 'Disable colored output'
complete -c distro-diskboot -s h -l help -d 'Show help'
complete -c distro-diskboot -s V -l version -d 'Show the version'