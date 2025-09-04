#!/usr/bin/env bash
set -euo pipefail

# -----------------------------
# Linux User & Directory Provisioning
# Idempotente, sem dependências externas.
# -----------------------------

DRY_RUN=0
USERS_FILE="users.csv"
DIRS_FILE="directories.csv"

log()  { printf "[%s] %s\n" "$(date +'%Y-%m-%d %H:%M:%S')" "$*"; }
info() { log "INFO  $*"; }
warn() { log "WARN  $*"; }
err()  { log "ERROR $*" >&2; }

usage() {
  cat <<EOF
Uso: sudo bash $0 [opções]

Opções:
  --users <arquivo>   Arquivo CSV de usuários (padrão: users.csv)
  --dirs  <arquivo>   Arquivo CSV de diretórios (padrão: directories.csv)
  --dry-run           Mostra ações sem aplicar mudanças
  -h, --help          Mostra esta ajuda

Formato users.csv:
  username,full_name,primary_group,extra_groups,home,shell,ssh_pubkey,sudo

Formato directories.csv:
  path,owner,group,mode
EOF
}

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --users)
      USERS_FILE="${2:-}"; shift 2;;
    --dirs)
      DIRS_FILE="${2:-}"; shift 2;;
    --dry-run)
      DRY_RUN=1; shift;;
    -h|--help)
      usage; exit 0;;
    *)
      err "Opção desconhecida: $1"; usage; exit 1;;
  esac
done

# Root check
if [[ "${EUID}" -ne 0 ]]; then
  err "Este script precisa ser executado como root (use sudo)."
  exit 1
fi

# Utilities
run() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[DRY-RUN] $*"
  else
    eval "$@"
  fi
}

group_exists() { getent group "$1" >/dev/null 2>&1; }
user_exists()  { id -u "$1" >/dev/null 2>&1; }

ensure_group() {
  local grp="$1"
  [[ -z "$grp" ]] && return 0
  if group_exists "$grp"; then
    info "Grupo já existe: $grp"
  else
    info "Criando grupo: $grp"
    run "groupadd \"$grp\""
  fi
}

detect_sudo_group() {
  if getent group sudo >/dev/null 2>&1; then
    echo "sudo"
  elif getent group wheel >/dev/null 2>&1; then
    echo "wheel"
  else
    # cria sudo se não existir
    info "Grupo 'sudo' não encontrado; criando."
    run "groupadd sudo"
    echo "sudo"
  fi
}

set_authorized_key() {
  local user="$1" home_dir="$2" ssh_key="$3"

  [[ -z "$ssh_key" ]] && return 0

  # Se for um caminho de arquivo existente, lê o conteúdo
  if [[ -f "$ssh_key" ]]; then
    ssh_key="$(cat "$ssh_key")"
  fi

  local ssh_dir="${home_dir}/.ssh"
  local auth_keys="${ssh_dir}/authorized_keys"

  info "Instalando chave SSH para ${user} em ${auth_keys}"
  run "mkdir -p \"$ssh_dir\""
  run "chmod 700 \"$ssh_dir\""
  # Append com verificação simples para evitar duplicatas exatas
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[DRY-RUN] Adicionaria chave a ${auth_keys} (sem duplicar)"
  else
    touch "$auth_keys"
    grep -qxF "$ssh_key" "$auth_keys" || echo "$ssh_key" >> "$auth_keys"
    chmod 600 "$auth_keys"
  fi
  run "chown -R \"${user}:${user}\" \"$ssh_dir\" || true"
}

ensure_user() {
  local username="$1" full_name="$2" primary_group="$3" extra_groups="$4" home_dir="$5" shell="$6" ssh_key="$7" sudo_flag="$8"

  ensure_group "$primary_group"

  # Normaliza separadores de grupos extras
  extra_groups="${extra_groups//;/,}"
  extra_groups="${extra_groups%,}"

  # Se home_dir vazio, usa padrão
  if [[ -z "$home_dir" ]]; then
    home_dir="/home/${username}"
  fi

  if user_exists "$username"; then
    info "Usuário já existe: $username (atualizando se necessário)"
    # Ajustes seguros (evita mover home automaticamente)
    [[ -n "$shell" ]] && run "usermod -s \"$shell\" \"$username\""
    [[ -n "$primary_group" ]] && run "usermod -g \"$primary_group\" \"$username\""

    # Grupos extras: mescla
    if [[ -n "$extra_groups" ]]; then
      # garante existência dos grupos
      IFS=',' read -ra arr <<< "$extra_groups"
      for g in "${arr[@]}"; do
        [[ -z "$g" ]] && continue
        ensure_group "$g"
      done
      run "usermod -a -G \"$extra_groups\" \"$username\""
    fi
  else
    info "Criando usuário: $username"
    local create_home_flag="-m"
    [[ -n "$home_dir" ]] && create_home_flag="-m -d \"$home_dir\""
    local shell_flag=""
    [[ -n "$shell" ]] && shell_flag="-s \"$shell\""

    if [[ -n "$extra_groups" ]]; then
      # garante existência dos grupos
      IFS=',' read -ra arr <<< "$extra_groups"
      for g in "${arr[@]}"; do
        [[ -z "$g" ]] && continue
        ensure_group "$g"
      done
      run "useradd $create_home_flag -c \"$full_name\" -g \"$primary_group\" -G \"$extra_groups\" $shell_flag \"$username\""
    else
      run "useradd $create_home_flag -c \"$full_name\" -g \"$primary_group\" $shell_flag \"$username\""
    fi
  fi

  # Sudo
  if [[ "${sudo_flag,,}" == "yes" ]]; then
    local sgroup
    sgroup="$(detect_sudo_group)"
    info "Adicionando ${username} ao grupo ${sgroup}"
    run "usermod -aG \"$sgroup\" \"$username\""
  fi

  # SSH key
  set_authorized_key "$username" "$home_dir" "$ssh_key"
}

process_users_csv() {
  local file="$1"
  [[ ! -f "$file" ]] && { warn "Arquivo de usuários não encontrado: $file (pulando)"; return; }

  info "Processando usuários de ${file}"
  local line
  while IFS=',' read -r username full_name primary_group extra_groups home_dir shell ssh_pubkey sudo_flag || [[ -n "${username:-}" ]]; do
    # Ignora linhas vazias/comentários
    [[ -z "${username:-}" ]] && continue
    [[ "${username:0:1}" == "#" ]] && continue
    # Trim spaces
    username="$(echo "$username" | xargs)"
    full_name="$(echo "${full_name:-}" | xargs)"
    primary_group="$(echo "${primary_group:-}" | xargs)"
    extra_groups="$(echo "${extra_groups:-}" | xargs)"
    home_dir="$(echo "${home_dir:-}" | xargs)"
    shell="$(echo "${shell:-}" | xargs)"
    ssh_pubkey="$(echo "${ssh_pubkey:-}" | xargs)"
    sudo_flag="$(echo "${sudo_flag:-}" | xargs)"

    ensure_user "$username" "$full_name" "$primary_group" "$extra_groups" "$home_dir" "$shell" "$ssh_pubkey" "$sudo_flag"
  done < "$file"
}

process_dirs_csv() {
  local file="$1"
  [[ ! -f "$file" ]] && { warn "Arquivo de diretórios não encontrado: $file (pulando)"; return; }

  info "Processando diretórios de ${file}"
  local line
  while IFS=',' read -r path owner group mode || [[ -n "${path:-}" ]]; do
    [[ -z "${path:-}" ]] && continue
    [[ "${path:0:1}" == "#" ]] && continue
    path="$(echo "$path" | xargs)"
    owner="$(echo "${owner:-}" | xargs)"
    group="$(echo "${group:-}" | xargs)"
    mode="$(echo "${mode:-}" | xargs)"

    ensure_group "$group"
    # dona do usuário pode não existir ainda se não estava no users.csv
    if ! user_exists "$owner"; then
      warn "Usuário dono '${owner}' não existe; diretório será criado e dono ajustado se/quando existir."
    fi

    info "Garantindo diretório: ${path} (owner=${owner}, group=${group}, mode=${mode})"
    run "mkdir -p \"$path\""
    if [[ -n "$owner" && -n "$group" ]]; then
      run "chown \"${owner}:${group}\" \"$path\" || true"
    fi
    if [[ -n "$mode" ]]; then
      run "chmod \"$mode\" \"$path\""
    fi
  done < "$file"
}

main() {
  info "Início da provisão (dry-run=${DRY_RUN}, users=${USERS_FILE}, dirs=${DIRS_FILE})"
  process_users_csv "$USERS_FILE"
  process_dirs_csv "$DIRS_FILE"
  info "Concluído."
}

main "$@"
