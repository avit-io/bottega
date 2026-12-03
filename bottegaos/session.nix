# Banco come sessione (ARCHITECTURE.md §5, passo 4). La shell di login resta POSIX: NixOS prepara
# l'ambiente con quella, e ssh, scp, rsync, git lanciano `$SHELL -c`, che qui non passa. Chi apre
# un terminale, o una finestra di tmux, trova banco; se banco non parte resta la shell.
{ banco }:
{ ... }: {
  environment.systemPackages = [ banco ];

  # Solo una shell interattiva su un terminale, e una volta: una shell lanciata da banco è una shell.
  programs.bash.interactiveShellInit = ''
    if [ -z "$BANCO_SESSION" ] && [ -t 0 ]; then
      export BANCO_SESSION=1
      ${banco}/bin/banco && exit
      echo "banco non è partito: questa è la shell" >&2
    fi
  '';

  # tmux nasce spesso dentro banco, e ne eredita BANCO_SESSION: le sue finestre aprono banco da sé.
  programs.tmux.enable = true;
  programs.tmux.extraConfig = ''
    set -g default-command '${banco}/bin/banco || exec "$SHELL"'
  '';
}
