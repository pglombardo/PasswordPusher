# Runbook: instalação, primeiro acesso, LDAP/SAML e primeiro push

Passo a passo completo, validado nesta instância de teste (homelab,
`192.168.0.220`), do zero até um usuário logado enviando sua primeira senha.
Cobre esta fork (branch `feature/identity-rbac-sso`) do PasswordPusher, que
adiciona LDAP, SAML, OIDC, SCIM e Teams/RBAC sobre o upstream -- ver
[`docs/sso.md`](sso.md) e [SPEC-0001](specs/0001-ldap-saml-sso-rbac.md) para
o detalhe técnico de cada feature.

## v1.0: o que já sai pronto de fábrica

A partir desta versão, instalar esta fork com `docker-compose.fork.yml` (raiz
do repo) já sai com:

- **Dockerfile builda do zero** (`containers/docker/Dockerfile`) -- a base foi
  trocada de `ruby:4.0.10-alpine` para `ruby:4.0.10-slim` (ver "Por que
  Debian, não Alpine" abaixo).
- **Requer login antes de criar push** (`PWP__ALLOW_ANONYMOUS=false`) --
  diferente do padrão do upstream (`true`, qualquer um pode enviar uma senha
  sem autenticar).
- **Banco persistente** (volume Docker) -- um rebuild/restart não apaga
  conta admin nem configuração de LDAP/SAML.
- **Boot code pré-preenchido** no formulário de first run -- não precisa
  mais inspecionar `docker logs`. Essa é uma troca deliberada de segurança
  por conveniência, ver "Boot code" na seção 3.

> **Esta fork ainda não publica uma imagem Docker própria no Docker Hub** --
> o `docker-compose.yml` da raiz (sem o sufixo `.fork`) é o do **upstream**
> (`pglombardo/pwpush:latest`, sem LDAP/SAML/Teams/SCIM). Use sempre
> `docker-compose.fork.yml` para esta fork.

## 1. Instalar

```bash
git clone <seu-fork> passwordpusher
cd passwordpusher
git checkout feature/identity-rbac-sso

# edite docker-compose.fork.yml e troque SECRET_KEY_BASE por um valor seu:
#   openssl rand -hex 64

docker compose -f docker-compose.fork.yml up -d --build
```

Isso builda a imagem localmente (não existe imagem pré-pronta ainda) e sobe
o container já com os defaults da seção anterior. Acompanhe com
`docker compose -f docker-compose.fork.yml logs -f`.

### Por que Debian, não Alpine

O `Dockerfile` usava `ruby:4.0.10-alpine` como base. Nesta versão específica
da imagem, o gem padrão `date` (`date_core.so`) foi linkado esperando um
símbolo exclusivo de glibc (`__isoc23_strtoul`, da extensão ISO C23 ao
`strtoul`) que **não existe em musl** -- a libc do Alpine. Confirmado com
`nm -D`/`strings` na própria imagem: o símbolo simplesmente não existe no
`ld-musl-x86_64.so.1` dela. O erro aparecia no passo `bootsnap precompile`:

```
Error relocating .../date-3.6.0/lib/date_core.so: __isoc23_strtoul: symbol not found
```

Isso **não era específico desta fork** -- é um bug da imagem oficial
`ruby:4.0.10-alpine` em si, reproduzido mesmo forçando o gem `date` a
compilar do zero (`bundle config set force_ruby_platform true`). A correção
já está no `Dockerfile` (`containers/docker/Dockerfile`): base trocada para
`ruby:4.0.10-slim` nos dois estágios (`build-env` e `app`), com os ajustes
que isso exige (`apk` → `apt-get`, Node 22 via tarball oficial já que o
`apt` do Debian trixie só tem Node 20 e `package.json` exige `>=22`,
`bundle config set build.sqlite3 "--enable-system-libraries"` pra não
compilar o SQLite do zero, resolução do caminho do `libjemalloc` em
runtime no `entrypoint.sh` já que ele varia por arquitetura, e
`LC_ALL=C.UTF-8` em vez de `en_US.UTF-8` -- Debian não vem com esse locale
pré-gerado, só com `C.UTF-8`).

**Build validado de ponta a ponta nesta sessão** direto do `Dockerfile` do repo (não mais uma
cópia local): `docker build -f containers/docker/Dockerfile -t pwpush-v1-check:latest .` a partir
de um clone limpo, seguido de first run completo (boot code pré-preenchido, conta criada,
`instance_role: owner` confirmado) e teste de que `/` sem sessão redireciona pra login
(`PWP__ALLOW_ANONYMOUS=false` funcionando).

### Se o build travar ou morrer (host com pouca RAM)

O `Dockerfile` já builda com `bundle config set jobs 1` (gems nativas compilam uma por vez, não em
paralelo) -- mitiga, mas não elimina, o risco em hosts pequenos. **Confirmado nesta sessão**: um
build com `--no-cache` num LXC de 2GB (com a stack Authentik/LDAP já rodando, ~1.17GB ocupado)
OOM-matou o `bundle install` (exit 137) antes dessa correção. Com `jobs 1`, o mesmo host completou
o build sem erro. Se ainda assim travar/morrer:
- Confira RAM livre antes (`free -h`) -- se outros containers (Authentik, LDAP, outra instância do
  pwpush) já ocupam a maior parte dos ~2GB, pare algum temporariamente para o build.
- `vmstat` mostrando `si`/`so` altos e pouco progresso no log por minutos é swap thrashing, não
  necessariamente travamento real -- `ps aux` deve mostrar `cc1`/`gcc` ainda com CPU ativa.
- Se travar de verdade, aumente a RAM da VM/LXC temporariamente para o build, ou builde em outra
  máquina e copie a imagem (`docker save`/`docker load`).

## 2. Subir o container

Com `docker-compose.fork.yml` (seção 1), já sobe com `HTTP_PORT=8080`,
volume persistente e `PWP__ALLOW_ANONYMOUS=false` -- nenhum passo extra
necessário. Esta seção é só para quem quiser rodar via `docker run` direto
(ex. sem compose, ou num host onde LDAP/Authentik também rodam e você
precisa de `--network host`):

```bash
mkdir -p /opt/pwpush-test-storage && chown -R 1000:1000 /opt/pwpush-test-storage

docker run -d --name pwpush-test --network host \
  -e SECRET_KEY_BASE=$(openssl rand -hex 64) \
  -e HTTP_PORT=8080 \
  -e PWP__ALLOW_ANONYMOUS=false \
  -v /opt/pwpush-test-storage:/opt/PasswordPusher/storage \
  pwpush-dev:latest
```

- **`HTTP_PORT=8080`**: a imagem escuta em `5100` (Puma) por trás do
  Thruster (proxy HTTP embutido), que por padrão tenta a porta `80` -- e
  isso falha porque o processo roda como usuário não-root (`pwpusher`).
  Sempre defina `HTTP_PORT` explicitamente para uma porta >1024.
- `--network host`: necessário só se LDAP/SAML/Authentik estiverem rodando
  na mesma máquina em `127.0.0.1` (caso deste runbook). Em produção, use
  `-p 8080:8080` normalmente e aponte LDAP/SAML para o host real.
- **`-v .../storage`**: **sempre monte um volume/bind mount aqui.** Sem isso
  o banco SQLite vive só dentro do container e some (admin, config de
  LDAP/SAML, tudo) se ele for removido ou recriado -- o que acontece toda
  vez que você muda uma env var, já que não dá para alterar env vars de um
  container já criado sem recriá-lo. Garanta que o dono seja `1000:1000`,
  já que o processo roda como o usuário não-root `pwpusher` (uid 1000)
  dentro do container.
- `docker logs pwpush-test` mostra a migração do banco e o boot do Puma/Thruster.

### Mudando uma env var depois sem perder dados

Se o container já está rodando **sem** volume (ex. não usou o compose file)
e você precisa mudar uma env var, primeiro copie o banco para fora antes de
remover o container:

```bash
mkdir -p /opt/pwpush-test-storage
docker cp pwpush-test:/opt/PasswordPusher/storage/. /opt/pwpush-test-storage/
docker stop pwpush-test && docker rm pwpush-test
chown -R 1000:1000 /opt/pwpush-test-storage
docker run -d --name pwpush-test --network host \
  -e SECRET_KEY_BASE=$(cat /root/pwpush_test_secret.txt) \
  -e HTTP_PORT=8080 \
  -e PWP__ALLOW_ANONYMOUS=false \
  -v /opt/pwpush-test-storage:/opt/PasswordPusher/storage \
  pwpush-dev:latest
```

Use o **mesmo** `SECRET_KEY_BASE` de antes (salve-o num arquivo na primeira
subida) -- trocar o `SECRET_KEY_BASE` invalida as sessões de login
existentes, mas não corrompe o banco. (Via compose, isso não é um problema:
`SECRET_KEY_BASE` já fica fixo no `docker-compose.fork.yml`, e `docker
compose up -d --build` reaproveita o volume automaticamente.)

Confirme que subiu:

```bash
curl -sI http://127.0.0.1:8080/
# HTTP/1.1 302 Found ... Location: http://127.0.0.1:8080/first_run
```

## 3. Primeiro acesso (first run)

A primeira conta criada vira automaticamente **instance owner** (acesso
total). Isso é protegido por um "boot code" gerado em runtime.

1. Abra `http://<host>:8080/` no navegador -- ele redireciona para
   `/first_run`. O campo **Boot Code** já vem preenchido.
2. Preencha Email e Password → **Create Admin Account**.
3. Você é logado automaticamente e redirecionado para `/admin`.

### Boot code: troca deliberada de segurança por conveniência

Por padrão (upstream e versões anteriores desta fork), o boot code só
aparece em `docker logs`/no arquivo `storage/first_run_boot_code.txt` -- a
ideia é provar que quem está criando a conta admin tem acesso ao host, não
só à tela de login na rede (ex. alguém correndo pra criar a conta antes do
operador real, numa instância exposta publicamente antes do primeiro
acesso). Nesta fork, por pedido explícito, o campo vem **pré-preenchido no
HTML para qualquer acesso**, não só local -- o que remove essa prova de
acesso para qualquer instância alcançável pela rede antes do primeiro login.

Se for expor esta instância publicamente **antes** de completar o first
run, isso é uma janela real de risco (quem chegar primeiro na URL vira
owner). Mitigue de um dos jeitos:
- Faça o first run antes de expor a porta publicamente (mais simples).
- Reverta o pré-preenchimento em `app/views/users/first_runs/new.html.erb`
  (remova `value: FirstRunBootCode.code` do campo `boot_code`) e volte a
  buscar o código via `docker logs`/`storage/first_run_boot_code.txt`.

Se o campo aparecer vazio (raro -- o servidor não conseguiu ler o próprio
arquivo de boot code), ele ainda é impresso em `docker logs`.

A partir daqui essa conta é a instance owner (`instance_role: owner`) --
único papel que pode configurar LDAP/SAML/OIDC/Teams e, se `Enforce SSO`
estiver ligado, o único que ainda consegue logar com senha local.

## 4. Configurar LDAP

Em **Admin → Authentication** (`/admin/authentication`):

1. Marque **Enable LDAP login**.
2. Preencha:
   - **Host** / **Port**: `127.0.0.1` / `389` (ou o IP real do seu servidor LDAP)
   - **Encryption**: `starttls` recomendado; `plain` só em dev/teste
   - **Service account DN**: `cn=svc_pwpush,ou=service-accounts,dc=pwpush,dc=test`
   - **Service account password**: a senha dessa conta de bind
   - **Base DN**: `dc=pwpush,dc=test`
   - **UID attribute** / **Email attribute** / **Group attribute**: de acordo
     com seu diretório (no LDIF de teste deste homelab, os padrões do
     formulário já servem)
3. Clique **Save**.
4. Clique **Test LDAP bind** -- confirma que a conta de serviço consegue
   bindar antes de confiar nela para autenticar usuários reais.
5. A tela de login agora mostra um formulário de login via diretório, abaixo
   do login local.

Teste: faça logout e logue como um usuário do diretório. Neste homelab,
LDIF de teste (`dev/identity/ldap/bootstrap/01-pwpush.ldif`):

| Usuário | Senha | Grupo LDAP |
|---|---|---|
| `alice` | `TestLdap123!` | `pwpush-xpto` |
| `bob` | `TestLdap123!` | `pwpush-qwerty` |
| `carol` | `TestLdap123!` | `pwpush-owners` |

> **Atenção:** nenhum grupo LDAP concede `instance_role: owner`
> automaticamente -- isso só acontece (a) para o primeiro usuário via first
> run, ou (b) via **promote** manual por um owner/admin existente em
> `/admin/users`. O grupo `pwpush-owners` no LDIF é só um nome de teste; sem
> um `GroupMapping` apontando para ele (seção 6), `carol` cai na Team
> `Default` como `member`, igual qualquer grupo sem mapeamento.

## 5. Configurar SAML

Em **Admin → Authentication**, mesma tela, seção SAML:

1. Marque **Enable SAML (SSO) login**.
2. **SP entity ID**: a URL pública desta instância (ex.
   `http://192.168.0.220:8080`). A tela mostra, ao lado, a **ACS/callback
   URL** que você precisa cadastrar no seu IdP:
   `http://192.168.0.220:8080/users/auth/saml/callback`.
3. **IdP metadata URL**: a URL de metadata do seu IdP (no Authentik:
   **Applications → Providers → <provider> → Metadata → Copy download URL**).
4. Salve, depois clique **Fetch IdP metadata** -- isso busca a URL de SSO e o
   certificado de assinatura do IdP automaticamente. Repita sempre que o IdP
   rotacionar o certificado.
5. Com a metadata buscada, a tela de login passa a mostrar um botão
   **Sign in with SSO**.

> **Se for usar o Authentik já configurado neste homelab** (ver
> `dev/identity/README.md`): o provider `pwpush-dev` ali foi criado com ACS
> URL `https://pushes.pwpush.test/users/auth/saml/callback` (um placeholder
> de domínio, não o IP:porta real desta instância). Para o login SAML
> funcionar de ponta a ponta contra esse provider existente, edite-o no
> Authentik (**Applications → Providers → pwpush-dev**) e troque a ACS
> URL/Audience para bater com o SP entity ID/callback reais desta instância
> (`http://192.168.0.220:8080/...`), ou crie um provider novo já com os
> valores certos. NameID deve ser `emailAddress` ou `persistent` -- pwpush
> rejeita qualquer outro formato.

Usuários de teste SAML já cadastrados no Authentik deste homelab:
`alice-saml` (grupo `xpto`) e `bob-saml` (grupo `qwerty`) -- **suas senhas
não foram registradas em nenhuma sessão anterior**; você precisa resetá-las
você mesmo em `http://192.168.0.220:9000` (ou me passar a senha, se quiser
que eu conduza esse teste).

## 6. Teams, papéis e mapeamento de grupo → Team

**O que já tem UI própria** (`/admin/teams`):
- Criar/editar/deletar Teams (nome + slug).
- Promover/revogar um usuário a administrador/owner (`/admin/users` →
  **Promote**/**Revoke** -- isso seta `instance_role: owner`, não existe
  botão de UI para o nível intermediário "admin" de escopo de time só).

**O que ainda não tem UI** (precisa de `rails console`/`runner` dentro do
container) **-- isto é uma lacuna real do produto nesta versão, não um passo
manual "por design"**:
- Criar um `GroupMapping` (grupo externo LDAP/SAML → Team + role).
- Adicionar um usuário a uma Team manualmente, sem passar por LDAP/SAML/SCIM.

Exemplos:

```bash
# mapear o grupo LDAP "pwpush-xpto" para a Team "XPTO" (crie a Team antes, em /admin/teams)
docker exec -it pwpush-test bin/rails runner '
team = Team.find_by!(slug: "xpto")
GroupMapping.create!(external_group: "pwpush-xpto", team: team, role: "member")
'

# mapear o grupo SAML "qwerty" (valor que vem no assertion, não um DN) para outra Team
docker exec -it pwpush-test bin/rails runner '
team = Team.find_by!(slug: "qwerty")
GroupMapping.create!(external_group: "qwerty", team: team, role: "member")
'

# adicionar manualmente um usuário já existente a uma Team (membership que o
# sync automático do LDAP/SAML/SCIM nunca toca ou remove)
docker exec -it pwpush-test bin/rails runner '
user = User.find_by!(email: "alguem@example.org")
team = Team.find_by!(slug: "xpto")
Membership.create!(user: user, team: team, role: "admin", source: "manual")
'
```

Papéis válidos em `GroupMapping#role`/`Membership#role` (escopo Team):
`member`, `admin`, `auditor`. `owner` é só `instance_role`, nunca
Team-scoped -- ver seção 4.

Depois de criar o mapeamento, o efeito aparece no **próximo login** do
usuário daquele grupo (JIT re-sincroniza a cada login) -- ou imediatamente,
se SCIM estiver habilitado e o IdP empurrar a mudança.

## 7. Primeiro push

Com um usuário logado (local, LDAP ou SAML):

1. A home (`/`) já é o formulário de criar push.
2. Escolha o tipo (senha, texto, URL, arquivo), cole o segredo, ajuste
   expiração (dias/visualizações) se quiser, e clique **Push**.
3. O link gerado (`/p/<token>`) é o que você compartilha -- quem abre vê o
   segredo uma vez (ou até o limite de visualizações configurado) e ele some
   depois disso.

Por padrão (`Settings.allow_anonymous` desligado), criar push exige estar
logado -- é por isso que os passos 3-6 vêm antes deste.

## Apêndice: stack de identidade (LDAP + Authentik) usada neste runbook

Já está rodando neste homelab (`192.168.0.220`). Para replicar em outra
máquina, ver `dev/identity/README.md` -- resumo:

```bash
cd dev/identity
cp .env.example .env   # preencha os segredos
docker compose up -d
```

| Serviço | Endereço | Observação |
|---|---|---|
| LDAP | `ldap://<host>:389` | Dados de teste via `ldap/bootstrap/01-pwpush.ldif` |
| phpLDAPadmin | `http://<host>:8081` | Login: `cn=admin,dc=pwpush,dc=test` |
| Authentik | `http://<host>:9000` | IdP SAML; setup inicial em `/setup/` |

Configurar o Authentik como IdP (Provider/Application SAML) é manual --
Authentik não tem um jeito trivial de provisionar isso via env var nesta
versão. Passo a passo completo em `dev/identity/README.md`, seção "Configurar
o Authentik como IdP SAML".
