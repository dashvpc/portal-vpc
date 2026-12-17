# Passo a passo — preparar a VPS (Hostinger KVM 4, Ubuntu 24.04)

Nada aqui depende de saber programar. Você copia, cola e confere o resultado.
Tudo roda **só na sua máquina** até a aplicação existir: nenhum serviço fica
aberto na internet nesta etapa. Isso é proposital.

Tempo estimado: 40 minutos.

---

## Passo 1 — Entrar na VPS

No painel da Hostinger, pegue o IP da VPS. No seu Windows, abra o PowerShell:

    ssh root@SEU_IP

Na primeira vez ele pergunta se confia na máquina: responda `yes`.

## Passo 2 — Criar um usuário que não seja o root

Trabalhar como `root` é o erro mais caro e mais comum. Um comando errado não
tem volta. Crie o seu usuário:

    adduser lucas
    usermod -aG sudo lucas

Ele pede uma senha. Guarde no gerenciador de senhas, não em arquivo de texto.

## Passo 3 — Chave SSH no lugar de senha

**No seu Windows** (PowerShell, não na VPS):

    ssh-keygen -t ed25519 -C "lucas-notebook"
    type $env:USERPROFILE\.ssh\id_ed25519.pub

Copie a linha que apareceu. **De volta na VPS**, como `lucas`:

    su - lucas
    mkdir -p ~/.ssh && chmod 700 ~/.ssh
    nano ~/.ssh/authorized_keys

Cole a linha, salve com `Ctrl+O`, `Enter`, saia com `Ctrl+X`. Depois:

    chmod 600 ~/.ssh/authorized_keys

Abra **outro** PowerShell e teste `ssh lucas@SEU_IP` antes de seguir. Se
entrou sem pedir senha, está certo. **Não feche a janela antiga ainda** — se o
próximo passo der errado, ela é a sua única porta de volta.

## Passo 4 — Fechar a porta para senha e para o root

    sudo nano /etc/ssh/sshd_config

Ajuste estas três linhas (tire o `#` da frente se houver):

    PermitRootLogin no
    PasswordAuthentication no
    PubkeyAuthentication yes

Salve e recarregue:

    sudo systemctl restart ssh

Teste numa janela nova. Só depois de entrar feche a antiga.

## Passo 5 — Firewall

    sudo ufw default deny incoming
    sudo ufw default allow outgoing
    sudo ufw allow OpenSSH
    sudo ufw enable
    sudo ufw status

Só a porta 22 fica aberta. Banco e painel ficam acessíveis **por túnel SSH**,
nunca expostos. É o que evita que seu banco de vendas apareça num scanner.

## Passo 6 — Atualizações de segurança automáticas

    sudo apt update && sudo apt upgrade -y
    sudo apt install -y unattended-upgrades
    sudo dpkg-reconfigure -plow unattended-upgrades

## Passo 7 — Docker

    curl -fsSL https://get.docker.com | sudo sh
    sudo usermod -aG docker lucas

Saia e entre de novo (`exit`, depois `ssh lucas@SEU_IP`) para o grupo valer.
Confira:

    docker --version && docker compose version

## Passo 8 — Subir o banco

    mkdir -p ~/portal-vpc && cd ~/portal-vpc

Envie os arquivos do projeto (`db/`, `infra/`) do seu Windows para cá. No
PowerShell, na pasta onde você baixou:

    scp -r db infra lucas@SEU_IP:~/portal-vpc/

De volta na VPS:

    cd ~/portal-vpc/infra
    cp .env.exemplo .env
    nano .env          # troque as três senhas
    docker compose up -d
    docker compose ps

Os três contêineres devem aparecer como `running`. O banco já sobe com o
esquema e as visões criados (os arquivos de `db/` rodam sozinhos na primeira
subida).

## Passo 9 — Conferir que as tabelas existem

    docker exec -it portal-db psql -U portal -d portal -c "\dt core.*"

Deve listar `empresa`, `produto`, `pedido`, `pedido_item`, `pedido_taxa` e as
demais.

## Passo 10 — Abrir o pgAdmin com segurança

**No seu Windows**:

    ssh -L 5050:127.0.0.1:5050 lucas@SEU_IP

Deixe essa janela aberta e acesse `http://localhost:5050` no navegador. O
painel está na sua VPS, mas só existe enquanto esse túnel estiver de pé.

Para conectar ao banco dentro do pgAdmin: host `db`, porta `5432`, banco
`portal`, usuário `portal`, senha a do `.env`.

---

## Testar o backup antes de precisar dele

Backup que nunca foi restaurado não é backup. Depois da primeira madrugada:

    ls -la ~/portal-vpc/infra/backups/daily/

Restaure para um banco de teste e confira que os dados vieram:

    docker exec -it portal-db psql -U portal -d postgres -c "CREATE DATABASE teste_restore;"
    gunzip -c ~/portal-vpc/infra/backups/daily/portal-ULTIMO.sql.gz | \
      docker exec -i portal-db psql -U portal -d teste_restore

Depois de conferir, apague o banco de teste.

Marque no calendário: **restaurar o backup uma vez por trimestre**.

## Levar o backup para fora da VPS

Se a VPS morrer, o backup morre junto. Uma vez por semana, do seu Windows:

    scp -r lucas@SEU_IP:~/portal-vpc/infra/backups/weekly ./backup-vps/

Guarde numa pasta do Google Drive que já está em implantação.
