# bash completion for distro-diskboot
# Install to /usr/share/bash-completion/completions/distro-diskboot

_distro_diskboot() {
  local cur prev words cword
  if declare -F _init_completion >/dev/null 2>&1; then
    _init_completion -n = || return
  else
    COMPREPLY=()
    cur=${COMP_WORDS[COMP_CWORD]}
    prev=${COMP_WORDS[COMP_CWORD - 1]}
  fi

  local commands="add remove list detect download deps install-deps loader help version"
  local loaders="systemd-boot grub limine refind efistub all"
  local distros="auto cachyos arch linuxmint ubuntu fedora"
  local distro_opts="--distro --edition --release --mirror"
  local iso_opts="--iso --download --tag --force --legacy --toram --no-toram --splash --no-splash --with-ucode --no-copytoram --cow-size --kernel-params"
  local target_opts="--store --esp --boot --install-loader --no-grub-update --delete-iso --timeout"
  local general_opts="--firmware --disk --loader-id --dry-run --yes --verbose --quiet --config --no-color --help --version"

  case $prev in
    --iso | --store | --esp | --boot | --config)
      compopt -o filenames 2>/dev/null
      COMPREPLY=($(compgen -f -- "$cur"))
      return
      ;;
    --disk)
      COMPREPLY=($(compgen -W "$(lsblk -dpno NAME 2>/dev/null)" -- "$cur"))
      return
      ;;
    --distro)
      COMPREPLY=($(compgen -W "$distros" -- "$cur"))
      return
      ;;
    --edition)
      local d="" e
      for ((i = 1; i < cword; i++)); do
        [[ ${words[i]} == --distro ]] && d=${words[i + 1]}
        [[ ${words[i]} == --distro=* ]] && d=${words[i]#--distro=}
      done
      case $d in
        cachyos) e="desktop handheld" ;;
        arch) e="latest" ;;
        linuxmint) e="cinnamon mate xfce" ;;
        ubuntu) e="desktop live-server kubuntu xubuntu lubuntu ubuntu-mate ubuntu-budgie" ;;
        fedora) e="workstation server xfce lxqt budgie cinnamon mate-compiz sway cosmic soas lxde miraclewm i3 kde-mobile" ;;
        *) e="desktop handheld latest cinnamon mate xfce live-server kubuntu xubuntu lubuntu ubuntu-mate ubuntu-budgie workstation server lxqt budgie mate-compiz sway cosmic soas lxde miraclewm i3 kde-mobile" ;;
      esac
      COMPREPLY=($(compgen -W "$e" -- "$cur"))
      return
      ;;
    --firmware)
      COMPREPLY=($(compgen -W "auto uefi bios" -- "$cur"))
      return
      ;;
    --release)
      COMPREPLY=($(compgen -W "latest 27 22.3 24.04 43" -- "$cur"))
      return
      ;;
    --loader)
      COMPREPLY=($(compgen -W "$loaders" -- "$cur"))
      return
      ;;
  esac

  if ((cword == 1)); then
    COMPREPLY=($(compgen -W "$commands $loaders $distro_opts $iso_opts $target_opts $general_opts" -- "$cur"))
    return
  fi
  if [[ $cword -eq 2 && (${words[1]} == add || ${words[1]} == remove) ]]; then
    COMPREPLY=($(compgen -W "$loaders $distro_opts $iso_opts $target_opts $general_opts" -- "$cur"))
    return
  fi
  if [[ ${words[1]} == loader && $cword -eq 3 ]]; then
    COMPREPLY=($(compgen -W "$loaders" -- "$cur"))
    return
  fi
  COMPREPLY=($(compgen -W "$distro_opts $iso_opts $target_opts $general_opts" -- "$cur"))
}

complete -F _distro_diskboot distro-diskboot