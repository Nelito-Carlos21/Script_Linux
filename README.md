
# Linux User & Directory Provisioning

Script Bash para criar **usuários**, **grupos**, **diretórios** e **permissões** automaticamente em uma máquina Linux nova.
Ideal para padronizar servidores e facilitar reuso via GitHub.

## 📦 Conteúdo do repositório
- `provision_users.sh` — script principal (Bash)
- `users.csv` — arquivo de exemplo para criação/gerenciamento de usuários
- `directories.csv` — arquivo de exemplo para criação/gerenciamento de diretórios
- `LICENSE` — licença MIT
- `.gitignore` — arquivos a ignorar no Git

## ✅ Requisitos
- Linux com utilitários padrão (`bash`, `useradd`, `groupadd`, `usermod`, `getent`)
- Permissões de **root** (execute com `sudo`)
- Git (para versionamento)

> **Não** há dependências externas como Python ou jq. O script usa apenas shell e comandos nativos.

---

## 🚀 Uso rápido

1) **Edite os arquivos de configuração** conforme sua necessidade:
   - `users.csv`
   - `directories.csv` (opcional)

2) **Execute o script como root** (ou com sudo):
```bash
sudo bash provision_users.sh   --users ./users.csv   --dirs  ./directories.csv
```

### Dry-run (simulação)
Para ver o que **seria feito** sem aplicar mudanças:
```bash
sudo bash provision_users.sh --dry-run
```

---

## 🧑‍💻 Formato do `users.csv`

Cabeçalhos esperados (na ordem):
```text
username,full_name,primary_group,extra_groups,home,shell,ssh_pubkey,sudo
```
- `username`: nome de login (ex.: `alice`)
- `full_name`: nome completo (evite vírgulas ou **use** `_` em vez de `,`)
- `primary_group`: grupo primário (será criado se não existir)
- `extra_groups`: grupos adicionais separados por `;` ou `,` (opcional)
- `home`: caminho do diretório home (opcional, padrão `/home/<username>`)
- `shell`: shell de login (ex.: `/bin/bash`) — opcional
- `ssh_pubkey`: **chave pública** SSH para `~/.ssh/authorized_keys` (opcional). Pode ser a chave inteira
  ou o caminho para um arquivo **já existente** no servidor.
- `sudo`: `yes` ou `no` (concede acesso sudo via grupo `sudo` ou `wheel`, conforme disponível)

Linhas iniciadas por `#` ou vazias são ignoradas.

### Exemplo
```csv
# username,full_name,primary_group,extra_groups,home,shell,ssh_pubkey,sudo
alice,Alice Silva,dev,git;docker,/home/alice,/bin/bash,ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI... alice@pc,yes
bob,Bob Souza,ops,,/home/bob,/bin/bash,,no
carol,Carol Lima,dev,git,,/bin/zsh,/root/keys/carol.pub,yes
```

> **Dica:** se `ssh_pubkey` apontar para um caminho de arquivo, o script lerá esse arquivo e adicionará seu conteúdo
a `authorized_keys` do usuário.

---

## 📁 Formato do `directories.csv` (opcional)

Cabeçalhos esperados (na ordem):
```text
path,owner,group,mode
```
- `path`: caminho do diretório (ex.: `/data/projetos`)
- `owner`: usuário dono (será criado se constar no `users.csv`)
- `group`: grupo dono (será criado se não existir)
- `mode`: permissão numérica (ex.: `750`)

### Exemplo
```csv
# path,owner,group,mode
/var/shared,root,dev,770
/home/dev/shared,alice,dev,770
```

---

## 🔐 O que o script faz
- Cria **grupos** ausentes (de `primary_group`, `extra_groups` e `directories.csv`)
- Cria/atualiza **usuários**:
  - define grupo primário e grupos extras
  - cria `home` se necessário (com permissões seguras)
  - configura `shell` se informado
  - instala **chave SSH** em `~/.ssh/authorized_keys` com permissões corretas
  - adiciona ao grupo `sudo` **ou** `wheel` (auto-detecção), se `sudo=yes`
- Cria **diretórios**, aplica `owner:group` e `chmod mode`
- É **idempotente**: pode ser executado múltiplas vezes com segurança
- Possui modo **`--dry-run`**

---

## 🛡️ Boas práticas
- Versione seus arquivos `users.csv`/`directories.csv` no GitHub
- Revise em **dry-run** antes de aplicar
- Evite vírgulas em `full_name` (ou substitua por `_`)
- Gerencie senhas via **chaves SSH**; o script não define senhas de login

---

## 🧪 Teste local rápido (simulado)
```bash
# Mostrar o que seria feito sem alterar o sistema
sudo bash provision_users.sh --users users.csv --dirs directories.csv --dry-run
```

---

## 📚 Links úteis
- Principais comandos do Linux: https://www.linux.ime.usp.br/~albasalo/Apostila/apostila.pdf
- Mais sobre usuários no Linux: https://www.infowester.com/usuarioslinux.php

---

## 📝 Licença
Licenciado sob a **MIT License**. Veja `LICENSE`.
