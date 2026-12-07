# SPEC-0001 — Identidade Corporativa: LDAP, SAML/SSO, Segmentação por Grupos e RBAC

| | |
|---|---|
| Status | Draft |
| Repositório | `leaoereno/PasswordPusher` (fork de `pglombardo/PasswordPusher`) |
| Base de código analisada | `master` @ `4206bb81` |
| Autor | Rafael Ereno + Claude |
| Data | 2026-12-07 |

## 0. Resumo executivo

O PasswordPusher (pwpush) OSS hoje é **mono-tenant e binário em permissões**: existe apenas
`User#admin` (`true`/`false`), autenticação local via Devise (e-mail/senha + TOTP opcional), e
`Push#user_id` isola os pushes por usuário — mas não existe conceito de **equipe**, **grupo** ou
**papel (role)** além de "admin" e "usuário comum". Não há nenhuma integração de federação de
identidade (`Gemfile` não traz `omniauth`, `omniauth-saml`, `net-ldap` ou qualquer gem de SSO).

Esta spec cobre três capacidades que, juntas, viram o pwpush "enterprise-ready":

1. **Federação de identidade**: login via **LDAP** (bind direto) e **SAML 2.0** (SSO), mantendo
   o login local do Devise como fallback configurável.
2. **Segmentação de usuários**: introdução de **Teams** (equipes/organizações internas) como
   unidade de agrupamento, com usuários podendo pertencer a uma ou mais teams.
3. **RBAC**: papéis (`owner`, `admin`, `member`, `auditor`) aplicados tanto globalmente (instância)
   quanto por team, substituindo o booleano `admin` por uma matriz de permissões auditável.

Isso evolui diretamente a PoC já validada (`passwordpusher-poc-backup-*`, Authentik + Traefik
forward-auth, "Opção 4") — lá, o Authentik fazia o gate de acesso *na frente* do pwpush via proxy
reverso, e o próprio pwpush só garantia isolamento por `user_id`. Esta spec move parte dessa
responsabilidade **para dentro do pwpush**: LDAP/SAML nativos, grupos reais, e papéis granulares,
reduzindo a dependência de um IdP externo ficar na borda e permitindo que instâncias sem Authentik
também tenham SSO.

## 1. Problema e objetivos

### 1.1 Problema atual

- Login local (e-mail/senha) não escala para empresas com diretório corporativo (AD/LDAP) ou IdP
  SAML (Okta, Azure AD, Authentik, Keycloak, OneLogin).
- Todo usuário não-admin tem exatamente os mesmos privilégios — não há "admin só da minha equipe",
  "auditor read-only", nem delegação.
- Não há agrupamento de usuários/pushes por equipe dentro da própria aplicação — só é possível
  simular isso com múltiplas instâncias ou com um proxy externo (como a PoC Authentik fazia).
- Provisionamento é 100% manual (`admin` promovido via `PATCH /admin/users/:id/promote`); não há
  de-provisionamento automático quando alguém saí do diretório corporativo (risco de offboarding,
  já levantado na PoC: "comportamento destrutivo de exclusão de conta").

### 1.2 Objetivos (produto)

1. Permitir login via **LDAP** (Active Directory, OpenLDAP, FreeIPA) e **SAML 2.0** (qualquer IdP
   padrão) sem precisar de proxy externo.
2. Mapear grupos do diretório (`memberOf` no LDAP, atributo de grupo no assertion SAML) para
   **Teams** e **Roles** dentro do pwpush — *just-in-time provisioning*.
3. Permitir múltiplas equipes dentro da mesma instância, com isolamento de pushes por equipe
   (equivalente ao que a PoC já provou com Authentik, mas nativo).
4. Introduzir RBAC com no mínimo 4 papéis (ver §3.3), configurável por instância e por team.
5. Manter 100% de compatibilidade com instalações single-tenant existentes (upgrade transparente).
6. Preservar o fluxo de API por token (`/api/*`), que **não** deve exigir sessão SSO — comportamento
   já validado na PoC e que deve continuar funcionando igual.

### 1.3 Não-objetivos (fora do escopo desta spec)

- SCIM provisioning completo (fica como extensão de Fase 5, ver §6).
- Multi-tenancy com isolamento de banco de dados por cliente (é "teams" dentro de uma instância,
  não "uma instância por cliente").
- Suporte a OAuth2/OIDC genérico — pode reaproveitar a mesma infraestrutura `omniauth` depois, mas
  não é pedido explícito nesta spec (ver §7, riscos/decisões).
- Substituir o Devise por outra stack de auth — construímos **sobre** o Devise existente.

## 2. Personas e histórias de usuário

| Persona | Necessidade |
|---|---|
| **Admin de TI / IdM** | Conectar o pwpush ao AD/LDAP corporativo ou ao IdP SAML da empresa sem editar código, só config. |
| **Admin de equipe** | Ver e gerenciar só os usuários e pushes da própria equipe, sem acesso a outras equipes. |
| **Usuário comum** | Logar com a conta corporativa (SSO), criar pushes, ver só os próprios e os da equipe se permitido. |
| **Auditor / Segurança** | Papel read-only para auditar pushes/acessos sem poder criar, editar ou apagar nada. |
| **Integração / CI** | Continuar usando API token sem nenhuma mudança — SSO não deve afetar `/api/*`. |

Histórias-chave:

- *Como admin de TI*, quero apontar o pwpush para o LDAP da empresa (host, bind DN, base DN) e ter
  os usuários logando com a conta de domínio, sem cadastro manual.
- *Como admin de TI*, quero configurar um IdP SAML (metadata URL/XML) e ter "Login com SSO" na tela
  de login, com fallback para login local se o SAML cair.
- *Como admin de equipe*, quero que todo usuário que entra no grupo LDAP `pwpush-xpto` apareça
  automaticamente na Team "XPTO" com papel `member`, sem eu precisar convidar manualmente.
- *Como auditor*, quero ver todos os pushes criados na minha equipe (metadata, não o conteúdo
  descriptografado) sem poder revogar nem apagar nada.
- *Como usuário de API/CI*, meu token continua funcionando exatamente como hoje, mesmo com SSO
  obrigatório ligado para a UI.

## 3. Especificação funcional

### 3.1 Login — modos suportados

Config global (`Settings.authentication`, novo bloco em `config/settings.yml`, seguindo o padrão
`PWP__` já usado no projeto):

```yaml
authentication:
  local:
    enabled: true          # login e-mail/senha (Devise) — hoje é o único modo
  ldap:
    enabled: false
    host: 'ldap.empresa.local'
    port: 389
    encryption: starttls    # plain | simple_tls | starttls
    bind_dn: 'cn=svc_pwpush,ou=service-accounts,dc=empresa,dc=local'
    bind_password: '<PWP__AUTH_LDAP_BIND_PASSWORD>'
    base_dn: 'ou=people,dc=empresa,dc=local'
    uid_attribute: 'sAMAccountName'   # ou 'uid' em OpenLDAP
    email_attribute: 'mail'
    group_attribute: 'memberOf'
    group_base_dn: 'ou=groups,dc=empresa,dc=local'
  saml:
    enabled: false
    idp_metadata_url: 'https://idp.empresa.local/application/saml/pwpush/metadata/'
    sp_entity_id: 'https://pushes.empresa.local'
    attribute_map:
      email: 'email'
      name: 'name'
      groups: 'groups'
  # Se login local, LDAP e SAML estiverem todos habilitados, a tela de login mostra os três.
  enforce_sso: false   # true = esconde o form local para usuários não-admin (admin sempre pode logar local, "break-glass")
```

- Isso espelha exatamente o padrão já existente (`enable_user_account_emails`, `PWP__*`), então a
  curva de aprendizado para quem já opera pwpush é baixa.
- `enforce_sso: true` nunca bloqueia **100%** do login local — sempre existe uma rota de
  "break-glass" (login local só para usuários com role `owner`), para não gerar lockout total se o
  IdP cair. Isso é um requisito de segurança não-negociável.

### 3.2 Teams (segmentação)

- Nova entidade **Team** (nome, slug, "default" flag).
- Usuário pode pertencer a N teams, via `Membership` (user, team, role).
- Toda instância existente ganha, na migração, uma team `Default` para a qual todos os usuários e
  pushes existentes são migrados automaticamente (zero-downtime, zero ação manual).
- `Push` ganha `team_id` (nullable para retrocompatibilidade com pushes "pessoais" fora de uma
  team, se o operador optar por não forçar teams).
- Listagem de pushes (`/`) passa a ser filtrada por team ativa do usuário (seletor de team se ele
  pertence a mais de uma, como um "workspace switcher").
- Isolamento: um usuário da team XPTO nunca vê pushes da team QWERTY — igual ao que a PoC já
  comprovava via `user_id`, agora generalizado para `team_id` + `user_id`.

### 3.3 RBAC — papéis e permissões

| Papel | Escopo | Pode |
|---|---|---|
| `owner` | Instância | Tudo. Único papel que pode logar local mesmo com `enforce_sso: true`. Configura LDAP/SAML/Teams. |
| `admin` | Instância ou Team | Gerencia usuários/pushes **dentro do seu escopo**. Admin de instância = admin de todas as teams; admin de team = só a sua. |
| `member` | Team | Cria, vê e expira os próprios pushes; vê pushes da team se a política da team permitir. |
| `auditor` | Instância ou Team | Read-only: vê metadados de pushes e audit logs, não cria/edita/apaga nada, nunca vê o payload descriptografado. |

Implementação: tabela `roles` (ou enum) + `memberships.role` para o escopo "team", e
`users.instance_role` (substituindo o atual `admin: boolean`) para o escopo "instância". Migração
automática: `admin: true` → `instance_role: 'owner'`; `admin: false` → `instance_role: 'member'`.

Autorização centralizada com **Pundit** (policy objects), não uma gem de "roles" pesada como
`rolify` — o domínio de permissões aqui é pequeno e explícito o suficiente para não precisar de
uma DSL de papéis dinâmica. Cada controller passa a chamar `authorize @push` /
`authorize @team` em vez do atual `before_action` ad-hoc de checar `current_user.admin?`.

### 3.4 Provisionamento Just-In-Time (JIT)

No primeiro login via LDAP/SAML:

1. Se não existe `User` com aquele e-mail/UID externo, cria um (sem senha local usável — ou com
   senha aleatória inutilizável, igual ao padrão Devise+Omniauth).
2. Mapeia grupos do diretório (`memberOf` LDAP / atributo `groups` do SAML assertion) → Teams, via
   tabela de mapeamento configurável `group_mappings` (`external_group_name` → `team_id` + `role`).
3. Se o grupo não tiver mapeamento, usuário cai na team `Default` com papel `member`.
4. Em cada login subsequente, memberships são **ressincronizadas** (grupo removido no AD → role/
   membership removida no pwpush) — fecha o gap de offboarding citado na PoC.

### 3.5 Admin UI

Novas telas em `/admin`:

- `/admin/authentication` — **editar** config de LDAP/SAML (decisão fechada em §4.6: UI, não
  arquivo/env) e testar conexão ("Test LDAP bind", "Test SAML metadata fetch") antes de salvar.
- `/admin/teams` — CRUD de teams, membros, mapeamentos de grupo externo.
- `/admin/users` (já existe) ganha coluna de "origem" (local/LDAP/SAML) e "teams".
- Audit log (já existe `AuditLog` no model do `Push`) ganha eventos: `sso_login`, `jit_provision`,
  `membership_sync`, `role_change`.

### 3.6 API

Sem mudanças de contrato. `/api/*` continua autenticado só por Bearer token
(`authentication_token` do `User`), exatamente como hoje — SSO/LDAP não se aplica a esse fluxo,
preservando o comportamento validado na PoC ("humano via SSO / máquina via token").

## 4. Especificação técnica

### 4.1 Arquitetura (alto nível)

```
                    ┌────────────────────────────────────────┐
 Browser ──HTTPS──▶ │ Devise (local) ─┬─ OmniAuth::Strategies::SAML
                    │                 ├─ Strategy LDAP custom (net-ldap bind)
                    │                 └─ (fallback local, se enforce_sso=false ou owner)
                    │                        │
                    │                        ▼
                    │              Pwpush::Identity::JitProvisioner
                    │                        │
                    │        ┌───────────────┴────────────────┐
                    │        ▼                                ▼
                    │   User (upsert)              Membership sync (Team + Role)
                    │        │                                │
                    │        ▼                                ▼
                    │   Pundit policies  ◀── instance_role / membership.role
                    └────────────────────────────────────────┘
 CI/Script ──Bearer token──▶ /api/* (inalterado, bypassa tudo acima)
```

### 4.2 Gems novas

| Gem | Uso | Observação |
|---|---|---|
| `net-ldap` | Bind/search LDAP | Mantido/mantida pela comunidade Ruby, sem dependência de libldap nativa — evita dor de build em container Alpine (o `Dockerfile` do pwpush usa Alpine). |
| `omniauth` | Framework de estratégias externas | Pré-requisito do `omniauth-saml`. |
| `omniauth-saml` | SAML 2.0 SP | Usa `ruby-saml` por baixo (assinatura/validação de assertion). |
| `omniauth-rails_csrf_protection` | Protege o `/users/auth/saml` contra CSRF/login forgery (recomendado oficialmente pela gem omniauth para apps Rails). |
| `pundit` | Autorização (RBAC) | Leve, sem geração de SQL dinâmico, fácil de testar. |

Não adotar: `devise_ldap_authenticatable` (projeto com baixa manutenção, acopla demais ao Devise
interno) — preferimos uma **estratégia OmniAuth customizada** para LDAP, para reusar o mesmo
pipeline de JIT provisioning do SAML (`request.env["omniauth.auth"]` como contrato único).

### 4.3 Modelo de dados (migrations)

```ruby
# 1) Teams
create_table :teams do |t|
  t.string  :name, null: false
  t.string  :slug, null: false, index: {unique: true}
  t.boolean :default_team, default: false
  t.timestamps
end

# 2) Memberships (user <-> team, com role)
create_table :memberships do |t|
  t.belongs_to :user, null: false, foreign_key: true
  t.belongs_to :team, null: false, foreign_key: true
  t.string :role, null: false, default: "member" # member | admin | auditor
  t.timestamps
end
add_index :memberships, [:user_id, :team_id], unique: true

# 3) Instance-level role (substitui users.admin)
add_column :users, :instance_role, :string, default: "member", null: false
# data migration: admin true -> 'owner', admin false -> 'member'
# users.admin é mantido como coluna read-only por 1 release (deprecada) e removido depois (ver §5)

# 4) Identidade externa federada
create_table :external_identities do |t|
  t.belongs_to :user, null: false, foreign_key: true
  t.string :provider, null: false   # 'ldap' | 'saml'
  t.string :uid, null: false        # DN (LDAP) ou NameID (SAML)
  t.jsonb  :raw_info                # atributos retornados, para debug/auditoria
  t.timestamps
end
add_index :external_identities, [:provider, :uid], unique: true

# 5) Mapeamento grupo externo -> team + role
create_table :group_mappings do |t|
  t.string :external_group, null: false     # ex: "CN=pwpush-xpto,OU=groups,DC=empresa,DC=local"
  t.belongs_to :team, null: false, foreign_key: true
  t.string :role, null: false, default: "member"
  t.timestamps
end

# 6) Push ganha team_id
add_reference :pushes, :team, foreign_key: true, index: true
```

### 4.4 Fluxo LDAP (estratégia customizada)

1. Form de login LDAP (usuário/senha) → `POST /users/auth/ldap`.
2. Controller/strategy faz **bind direto** com as credenciais do usuário (não com a conta de
   serviço) contra `host:port`, usando `base_dn` + `uid_attribute` para resolver o DN — bind do
   próprio usuário é o único jeito seguro de validar a senha sem armazená-la.
3. Se bind ok, busca atributos (`email_attribute`, `group_attribute`) com a conta de serviço
   (`bind_dn`/`bind_password`) ou com a sessão já autenticada, conforme suporte do diretório.
4. Resultado normalizado no mesmo formato de `omniauth.auth` (`uid`, `info.email`,
   `extra.raw_info.groups`) para reaproveitar o `JitProvisioner` compartilhado com SAML.
5. Erros de bind (credenciais inválidas, LDAP fora do ar) **nunca** vazam detalhes do diretório na
   UI (mensagem genérica "credenciais inválidas"), mas logam detalhe no audit log para o admin.

### 4.5 Fluxo SAML

1. `GET /users/auth/saml` → redireciona para o IdP (`omniauth-saml` monta o `AuthnRequest`).
2. IdP autentica e faz POST do assertion em `/users/auth/saml/callback`.
3. `ruby-saml` valida assinatura/certificado contra o metadata do IdP (`idp_metadata_url`,
   cacheado e com refresh periódico via job, não buscado a cada login).
4. `JitProvisioner` roda igual ao fluxo LDAP.
5. Single Logout (SLO) é **fase 2** desta funcionalidade (opcional) — fase 1 cobre só SP-initiated
   login.

### 4.6 Config: onde fica o segredo do IdP/LDAP

**Decisão (2026-12-07, revisada):** configuração de LDAP/SAML — host, bind DN, bind password,
atributos, IdP metadata URL, mapeamento grupo→team/role — é editável via **UI de admin**
(`/admin/authentication`), não via `config/settings.yml`/`PWP__*`. Isso diverge do padrão de
configuração usado no resto do pwpush hoje (ver nota de trade-off abaixo), mas foi a escolha
deliberada do mantenedor do fork para este recurso especificamente, priorizando self-service para
quem administra a instância sem acesso ao processo de deploy.

Implicações técnicas dessa escolha:
- Segredos (bind password do LDAP, certificado/chave do SP SAML) são persistidos **criptografados
  em repouso** no banco (usar `ActiveRecord::Encryption`, já disponível no Rails, não um novo gem),
  nunca em texto plano em coluna comum.
- Toda alteração de configuração gera entrada de **audit log** (quem mudou, o quê, quando) — ver
  §4.7 Segurança.
- A tela de admin inclui um botão "Testar conexão" (bind LDAP de teste / fetch do metadata SAML)
  antes de salvar, para reduzir o risco de lockout por config inválida.
- `enforce_sso` e o restante das flags *não relacionadas a segredo* (ex. feature flags gerais do
  pwpush) continuam via `PWP__*` como hoje — a mudança de mecanismo é específica para a config de
  identidade federada, não um precedente geral para abandonar o padrão `config` gem no resto do
  projeto.
- Fallback de emergência: se o banco ficar inacessível ou a config ficar corrompida, login local
  (`owner`/break-glass) precisa continuar funcionando independente dessa tabela — ver §4.7.

> Trade-off aceito conscientemente: perde-se a simplicidade de "tudo é infra-as-code" que o resto
> do pwpush tem hoje, em troca de um recurso mais acessível para operadores não-devs. Decisão
> fechada — não é mais um item aberto em §7.

### 4.7 Segurança

- LDAP: `encryption: starttls` como padrão recomendado na doc; `plain` só permitido com aviso
  explícito ("não use em produção") — mesmo padrão de alerta que o pwpush já usa para
  `host_protocol`/TLS.
- SAML: validação de assinatura obrigatória; `NameID` format aceito só `emailAddress` ou
  `persistent` (rejeitar `unspecified` sem mapeamento de e-mail, para não permitir conta sem e-mail
  rastreável).
- Rate limiting no bind LDAP e no callback SAML (reaproveitar `rack-attack`/throttle já presente no
  projeto, se houver, ou adicionar).
- Audit log de **toda** tentativa de login SSO (sucesso e falha), reaproveitando o padrão já usado
  em `Pwpush::Metrics.increment(:authentication_events, labels: {event: ..., mfa: ...})`.
- "Break-glass" local login para `owner` sempre disponível, independente de `enforce_sso` — ver
  §3.1.
- Nenhum payload de push é exposto a `auditor`; policies do Pundit garantem isso no nível de
  serializer/view, não só de controller.

### 4.8 Testes

- Specs de `JitProvisioner` com fixtures de `omniauth.auth` simulando LDAP e SAML.
- Specs de `GroupMappingResolver` (grupo externo → team/role), incluindo caso "grupo sem mapeamento
  → Default/member" e caso "usuário removido do grupo → membership removida".
- Policies do Pundit 100% cobertas (matriz papel × ação × recurso).
- Teste de integração "break-glass": com `enforce_sso: true` e LDAP fora do ar, `owner` ainda
  consegue logar local.
- Teste de regressão explícito: `/api/*` com Bearer token continua funcionando com
  `enforce_sso: true`.

## 5. Compatibilidade e migração

- **Zero-downtime**: migrations criam `Default` team e migram todo `User`/`Push` existente para
  ela automaticamente, no mesmo deploy que introduz as tabelas — não é uma etapa manual separada.
- Coluna `users.admin` fica como **deprecated alias** por um release, documentada no
  `UPGRADE-2.0.md`-style changelog do projeto, e removida só depois. Implementado em Fase 1: o
  método `User#admin?` (lido por toda a área `/admin` hoje) passa a delegar para
  `instance_role.in?(%w[owner admin])` — não só `'owner'` — porque o único tier de admin que existe
  hoje (via botão "Promote") sempre significou controle total (equivale a `owner` no novo modelo),
  mas o tier `admin` (mais restrito, alcançável via mapeamento de grupo LDAP/SAML nas Fases 2/3)
  também precisa continuar passando pelos mesmos gates de rota/view que já usam `admin?`. Há também
  `User#owner?`, mais estrito (só `instance_role == 'owner'`), reservado para o break-glass da
  Fase 4 e para configurar LDAP/SAML/Teams. A coluna `admin` em si continua sendo escrita
  (dual-write) pelos mesmos pontos que hoje a escrevem via SQL direto (`Admin::UsersController`,
  first-run, `PasswordPusher.grant_system_admin!`), para que `User.where(admin: true)` continue
  correto enquanto a coluna não é removida.
- Instalações que não configurarem LDAP/SAML continuam 100% iguais a hoje (login local, sem teams
  visíveis na UI se só existir a `Default`).

## 6. Roadmap de implementação

Fases pensadas para serem **shippable independentemente** (cada uma é um PR/release útil por si só).

### Fase 0 — Design spike & fundação (1–2 semanas) — **concluída em 2026-12-07**
- Esta spec revisada e aprovada.
- Decisão fechada sobre §4.6 (config via **UI**, não arquivo) — OIDC (§7) segue aberto, não bloqueia
  a Fase 1.
- Setup de ambiente de teste: LDAP de dev (`bitnamilegacy/openldap` em docker-compose, dados fake) +
  IdP SAML de dev (Authentik, Provider/Application `pwpush-dev` configurados) — rodando no LXC
  dedicado `pwpush-identity-dev` (192.168.0.220) do homelab, não localmente.
- Branch `feature/identity-rbac-sso` criada a partir do fork; `bin/ci` (Minitest/`ActiveSupport::ContinuousIntegration`,
  não GitHub Actions) do projeto já cobre specs novas automaticamente, sem config extra.

**Critério de saída:** ✅ ambiente de dev com LDAP + SAML de teste rodando, validado ponta a ponta
(ver `dev/identity/README.md`).

### Fase 1 — Teams & RBAC (fundação de dados) — 2–3 semanas — ✅ código completo, pendente `bundle install` + `bin/ci`
- ✅ Migrations de `teams`, `memberships`, `external_identities`, `group_mappings`, `pushes.team_id`,
  `users.instance_role` — e `db/schema.rb` atualizado manualmente (ver nota abaixo).
- ✅ Migração automática de dados existentes (`Default` team, `admin` → `instance_role`), com
  testes de migration em isolamento (`test/migrations/`).
- ✅ Policies cobrindo `Push`, `Team`, `User` (ainda sem LDAP/SAML — role atribuída manualmente
  pelo admin, como hoje), com testes isolados em `test/policies/`. **Não** usa a gem `pundit`
  ainda (ver nota abaixo) e **não** está conectada a nenhum controller (`authorize` calls) nesta
  passada — decisão deliberada para zero regressão em código que não pôde ser testado ponta a
  ponta neste ambiente.
- ✅ Admin UI: `/admin/teams` (CRUD) e `/admin/users` com coluna de team/role.
- **Nenhuma mudança visível** para instâncias que não usam teams (tudo cai na `Default`).

**Nota de ambiente:** esta passada foi feita sem Ruby/Bundler instalados localmente, então (1)
`bin/ci` nunca rodou sobre este código — ver [[feedback_pwpush_poc_debugging]] — e (2) a gem
`pundit` não foi adicionada ao `Gemfile` porque `Gemfile.lock` não pode ser regenerado com
segurança sem Bundler (checksums inválidos quebrariam `bundle install --deployment`/CI). Os
policy objects em `app/policies/` são Pundit-shaped de propósito (mesma assinatura
`initialize(user, record)`, classe `Scope`) para a troca ser um diff quase zero depois de um
`bundle add pundit` real. **Antes de dar a Fase 1 como fechada**, alguém com Ruby local precisa
rodar `bin/ci` nesta branch e, se tudo passar, decidir se/quando conectar `authorize` nos
controllers e trocar para a gem real.

**Critério de saída:** RBAC funcional com atribuição manual de papéis; testes de policy 100%
verdes; nenhuma regressão no fluxo de API. *(Testes escritos e revisados manualmente; execução
real pendente — ver nota de ambiente acima.)*

### Fase 2 — LDAP (2–3 semanas) — ✅ código completo, pendente gem `net-ldap` real + `bin/ci`
- ⚠️ **Desvio de escopo deliberado**: implementado como um controller comum
  (`Users::LdapSessionsController`, `POST /users/auth/ldap`), **não** como uma estratégia
  OmniAuth — evita puxar `omniauth`/`omniauth-saml`/`omniauth-rails_csrf_protection` já na Fase 2
  (ficam só pra Fase 3), já que o `net-ldap` isolado já é um bloqueio grande neste ambiente (ver
  nota abaixo). O contrato de saída é o mesmo (`uid`/`email`/`groups`/`raw_info`) que
  `JitProvisioner` espera, então a Fase 3 pluga a estratégia OmniAuth real sem mudar
  `JitProvisioner`/`GroupMappingResolver`.
- ⚠️ **Config não é `Settings.authentication.ldap`/`PWP__*`**: é a tabela `authentication_settings`
  (1 linha, `AuthenticationSetting.current`), editável em `/admin/authentication` — essa parte já
  tinha sido decidida e fechada no §4.6 da Fase 0, o texto antigo deste bullet (`Settings.*`) é que
  estava desatualizado.
- ✅ `Pwpush::Identity::JitProvisioner` (find-or-create de `User` + `ExternalIdentity`) e
  `Pwpush::Identity::GroupMappingResolver` (sync de `Membership`s a partir de grupos, só toca
  memberships com `source: "jit"` — nunca uma concedida manualmente, ver
  `db/migrate/20261207160200_add_source_to_memberships.rb`). Ambos puramente ActiveRecord, sem
  depender de nenhuma gem nova — testados em `test/lib/pwpush/identity/`.
- ✅ `Pwpush::Identity::LdapAuthenticator` escrito contra a API real do `net-ldap` (bind do próprio
  usuário, nunca a conta de serviço, pra validar senha), mas com todo `Net::LDAP`/`require
  "net/ldap"` dentro de corpo de método — carrega sem erro mesmo sem a gem instalada, e falha de
  forma limpa (`Result.failure("the net-ldap gem is not installed...")`) se alguém tentar logar
  antes da gem existir de verdade.
- ✅ Tela de login (`devise/sessions/new.html.erb`) ganha o form LDAP quando
  `AuthenticationSetting.current.ldap_enabled?`.
- ✅ `/admin/authentication` (editável, não só leitura — diverge do texto antigo deste bullet, que
  já estava inconsistente com o §4.6 fechado na Fase 0) com "Test LDAP bind", **owner-only**
  (`current_user.owner?`, mais estrito que o resto do `/admin`).
- ✅ `AuthenticationEvent` (tabela nova, não o `AuditLog` existente — esse é `push_id` `NOT NULL`,
  não cabe um evento sem push) cobrindo `login_success`/`login_failure`/`jit_provision`/
  `membership_sync`/`config_change`.
- ✅ Segredo do bind (`ldap_bind_password`) criptografado com `ActiveRecord::Encryption` nativo do
  Rails (não configurado neste projeto até agora — ver novo
  `config/initializers/active_record_encryption.rb`, mesmo padrão de chave-com-default-inseguro-
  documentado que `lockbox.rb` já usa pra `PWPUSH_MASTER_KEY`, mas com aviso de produção porque
  aqui o segredo é uma credencial de serviço do diretório, não payload de push).
- ❌ **Não implementado nesta passada** (fora de escopo da Fase 2, não um corte): `enforce_sso`
  (coluna existe, forma admin edita, mas **nada lê/enforça** ainda — é da Fase 4); resync em cada
  login além do que `JitProvisioner`/`GroupMappingResolver` já fazem a cada chamada (já cobre o
  "grupo removido → membership removida" da Fase 2, mas rate limiting no endpoint de login é Fase
  4); 2FA/OTP para login LDAP (login LDAP não passa pelo fluxo de OTP local, decisão deliberada —
  o diretório é o fator de autenticação).

**Nota de ambiente (mais severa que a da Fase 1):** além de não ter como rodar `bin/ci` (mesmo
motivo da Fase 1), aqui **nem a gem pôde ser adicionada** — `net-ldap` não está no `Gemfile`/
`Gemfile.lock`. Confirmado nesta sessão: sem Ruby/Bundler local, sem Docker rodando, e via SSH no
LXC do homelab (192.168.0.220) também não há Ruby (só Docker pra stack LDAP/Authentik). Usuário
decidiu (2026-12-07): escrever tudo e rodar `bundle add net-ldap` + `bin/ci` depois, de onde quer
que seja, em vez de pausar a Fase 2 esperando provisionar um ambiente Ruby real. Os testes de
`Pwpush::Identity::LdapAuthenticator` cobrem só o caminho "gem ausente" (se auto-skipam quando a
gem for instalada, ver `test/lib/pwpush/identity/ldap_authenticator_test.rb`) — bind/search reais
contra LDAP **nunca foram exercitados**.

**Critério de saída:** login via LDAP funcionando ponta a ponta contra o OpenLDAP de dev, com
mapeamento de grupo → team validado. *(Não atingido ainda — depende de `bundle add net-ldap` +
`bin/ci` + um teste manual real contra o LDAP de dev da Fase 0.)*

### Fase 3 — SAML / SSO (2–3 semanas, pode rodar em paralelo com a Fase 2 por outra pessoa) — ✅ código completo, pendente gem real + `bin/ci`
- ⚠️ **Desvio de escopo deliberado, maior que o da Fase 2**: implementado como controller comum
  (`Users::SamlSessionsController`, `GET /users/auth/saml` + `POST /users/auth/saml/callback`)
  direto sobre a gem `ruby-saml` (`OneLogin::RubySaml::Settings`/`Authrequest`/`Response`), **não**
  via `omniauth`/`omniauth-saml`/`omniauth-rails_csrf_protection` + `Devise::Models::Omniauthable`.
  Motivo: o módulo `:omniauthable` do Devise exige a gem `omniauth` **já carregada** no momento em
  que `app/models/user.rb` chama `devise(*devise_modules)` — sem a gem instalada, isso quebraria o
  boot da aplicação **inteira** (toda página, não só SAML), não só a feature. Ir direto no
  `ruby-saml` preserva a mesma propriedade de segurança do `LdapAuthenticator` (toda referência à
  gem dentro de corpo de método, `require` tardio, nunca no nível de classe/módulo) — ver
  `lib/pwpush/identity/saml_authenticator.rb`. Gem real necessária agora é só `ruby-saml`, não o
  trio original.
- ✅ `Pwpush::Identity::SamlMetadataFetcher`: busca e faz parse do metadata XML do IdP (URL SSO +
  certificado) via `Net::HTTP` + `REXML` — **ambos stdlib/já em `Gemfile.lock`** (confirmado:
  `rexml` já é dependência transitiva de outra gem), então essa parte **não tem o problema de gem
  ausente** e tem testes reais de parsing (`test/lib/pwpush/identity/saml_metadata_fetcher_test.rb`,
  XML de metadata realista fixo no teste, sem rede). Acionado por um botão "Fetch IdP metadata" no
  admin, não por job periódico — ver nota de escopo abaixo.
- ✅ `Pwpush::Identity::SamlAuthenticator`: escrito contra a API documentada do `ruby-saml`
  (`is_valid?`, `name_id`, `attributes[]`/`attributes.multi`), mesmo padrão lazy-require/
  fails-closed do `LdapAuthenticator`. **Nunca executado** — API exata não confirmada contra uma
  instalação real da gem.
- ✅ Reuso de `Pwpush::Identity::JitProvisioner`/`GroupMappingResolver` da Fase 2, sem nenhuma
  mudança — o contrato de saída (`uid`/`email`/`groups`/`raw_info`) já era o mesmo.
- ✅ `/admin/authentication` ganha os campos SAML (metadata URL, SP entity ID, atributos
  email/name/groups) e o botão "Fetch IdP metadata"; mostra a ACS URL e o Entity ID que o admin
  precisa colar no IdP (mesma info que a Fase 0 configurou manualmente no Authentik).
- ✅ Tela de login ganha "Sign in with SSO" quando `AuthenticationSetting#saml_ready?` (enabled +
  metadata já buscada com sucesso).
- ❌ **Fora de escopo nesta passada** (bullets do roadmap original, não cortes silenciosos): job
  periódico de refresh do metadata (§4.5 ponto 3 pedia isso — fica manual/admin-triggered por
  agora); Single Logout (SLO, já listado como "fase 2 opcional" no próprio §4.5); endpoint de
  metadata do **SP** (`/users/auth/saml/metadata`) para o IdP consumir — a Fase 0 provou que
  configurar manualmente no Authentik funciona sem isso; assinatura do AuthnRequest pelo SP (sem
  chave/certificado de SP nesta passada — funciona com IdPs que não exigem request assinado, como
  o Authentik da Fase 0 com "implicit consent").

**Nota de ambiente:** mesma situação da Fase 2 — sem Ruby/Bundler em lugar nenhum acessível nesta
sessão. `ruby-saml` não está no `Gemfile`/`Gemfile.lock`. Testes de `SamlAuthenticator` cobrem só
o caminho "gem ausente" e se auto-pulam quando a gem aparecer; o parsing de metadata
(`SamlMetadataFetcher`) é a única parte desta fase com testes que exercitam lógica real, já que
usa só stdlib.

**Critério de saída:** login via SAML funcionando com Authentik **e** com um segundo IdP. *(Não
atingido — depende de `bundle add ruby-saml` + `bin/ci` + validação manual contra o Authentik de
dev da Fase 0; um segundo IdP nem foi provisionado ainda.)*

### Fase 4 — Enforcement, break-glass e hardening — 1–2 semanas — ✅ completa, pentest real feito
- ✅ `enforce_sso` com exceção de break-glass para `owner`: checado em
  `Users::SessionsController#reject_if_sso_enforced_and_not_owner!`, **antes** de qualquer
  verificação de senha (uma conta bloqueada nunca tem a senha comparada). Tela de login esconde o
  form local atrás de um `<details>` ("Instance owner emergency sign-in") quando `enforce_sso` está
  ligado, mas nunca o remove — owner sempre consegue chegar lá. Testado com LDAP configurado e
  apontando pra host inexistente, confirmando que um IdP fora do ar não bloqueia o owner
  (`test/integration/enforce_sso_test.rb`).
- ✅ Resync de memberships a cada login — **já existia desde a Fase 2**: `JitProvisioner#call`
  chama `GroupMappingResolver.sync!` em **todo** login (não só no primeiro), tanto no fluxo LDAP
  quanto SAML. Nada novo foi necessário aqui.
- ✅ Rate limiting: `rack-attack` **já era dependência real do projeto** (`Gemfile`/`Gemfile.lock`,
  não um gem novo bloqueado) — adicionados throttles `ldap-logins/ip`, `ldap-logins/username` e
  `saml-callback/ip` em `config/initializers/rack_attack.rb`, mesmo orçamento (5 tentativas/20s)
  dos throttles de login local já existentes. Testado em
  `test/integration/ldap_saml_throttle_test.rb`.
- ✅ Validação de `NameID` format no SAML (§4.7): `SamlAuthenticator` agora rejeita qualquer
  formato fora de `emailAddress`/`persistent` — validado contra uma assertion real e assinada
  (ver [[project_pwpush_identity_rbac_spec]] em memória): rejeitou corretamente `transient`.
- ✅ Documentação: `docs/sso.md` novo (LDAP, SAML, Teams/RBAC, enforce_sso/break-glass, rate
  limiting, audit log, achados do pentest) + `Configuration.md` ganhou um link pra ele. **Não**
  inclui changelog: o projeto não mantém um `CHANGELOG.md` manual — usa Release Drafter a partir
  de labels de PR (`RELEASE.md`), que só se aplica quando isto for de fato mergeado como PR.

**Critério de saída:** pentest interno leve (checklist OWASP ASVS para SSO/LDAP) sem achados
críticos; doc publicada. **Feito de verdade** (brakeman + bundler-audit limpos, revisão manual
guiada por ASVS). Achados e correções:

1. **Crítico — injeção de filtro LDAP**: `LdapAuthenticator` construía seus filtros de busca com
   `Net::LDAP::Filter.eq`, que a própria doc da gem diz não escapar nada, sobre o `username`
   vindo direto do form de login (entrada não confiável). O caminho mais sério: depois do bind
   correto do próprio usuário, o mesmo `username` malicioso era reusado na busca de
   `memberUid`/`member` dos grupos — podendo fazer o `GroupMappingResolver` ver pertencimento a um
   grupo (ex. o mapeado para `owner`) que o usuário não tem de verdade. Corrigido trocando por
   `Filter.equals` (escapa). Commit `13c9d508`.
2. **Crítico — account takeover via JIT por e-mail**: `JitProvisioner` vinculava automaticamente
   qualquer identidade externa nova a uma conta local **já existente** só por bater o e-mail —
   sem nenhuma verificação de que o diretório/IdP que afirma esse e-mail é confiável para
   substituir a conta local. Um diretório que deixa o próprio usuário editar seu atributo de
   e-mail, ou um IdP comprometido/mal configurado, sequestraria qualquer conta local preexistente
   só afirmando o e-mail dela. Corrigido: agora é opt-in
   (`AuthenticationSetting#jit_link_existing_accounts_by_email`, **false por padrão**) — sem o
   opt-in, o login é recusado e logado como `login_failure`, nunca silenciosamente aceito.
3. **Hardening — replay de assertion SAML**: nada impedia que um `SAMLResponse` válido capturado
   fosse reenviado pra abrir uma segunda sessão enquanto estivesse dentro da janela de validade.
   Adicionado `SamlAuthenticator#claim_assertion_once!` (dedup pelo ID da assertion, via
   `Rails.cache`, TTL = janela de validade da própria assertion) mais o binding opcional do
   `AuthnRequest` original via sessão (`expected_request_id`).
4. Sem achados do Brakeman (0 avisos em 49 controllers/13 models/122 templates) nem do
   `bundler-audit` (0 CVEs conhecidas em `net-ldap 0.21.0`/`ruby-saml 1.18.1`/demais gems).

Nenhum achado crítico restante.

### Fase 5 — Extensões opcionais (pós-GA, sem data fixa) — ✅ completa
- ✅ **Single Logout (SLO) SAML.** `SamlMetadataFetcher` agora também extrai o
  `SingleLogoutService` (binding HTTP-Redirect) do metadata do IdP, em
  `authentication_settings.saml_idp_slo_url` (opcional -- nem todo IdP anuncia um; SAML
  login/logout continuam funcionando sem ele, ver `AuthenticationSetting#saml_slo_ready?`).
  `SamlAuthenticator` ganhou `#logout_request_url` (SP-initiated, builder), `#process_logout_response`
  (valida a resposta do IdP ao nosso LogoutRequest) e `#process_logout_request` (parser para um
  LogoutRequest não solicitado, iniciado pelo IdP). `Users::SessionsController#destroy` desvia
  para SLO quando o usuário autenticou via SAML e o IdP tem SLO configurado; a sessão local é
  limpa de imediato (antes do redirect pro IdP), já que o usuário está saindo do app de qualquer
  forma. `Users::SamlSessionsController#slo_callback` é o único endpoint dado ao IdP, tratando as
  duas direções pelo parâmetro recebido (`SAMLResponse` vs `SAMLRequest`) -- front-channel: a
  mesma sessão local que estiver no cookie do browser que chamar esse endpoint é encerrada,
  independente do NameID bater exatamente. Validado de verdade contra as classes reais do
  `ruby-saml` (`Logoutrequest`/`Logoutresponse`/`SloLogoutrequest`/`SloLogoutresponse`), sem stub
  -- a verificação de assinatura dessas classes só roda se `Signature` vier nos GET params, o que
  não é o caso aqui (binding redirect não-assinado, o cenário mais comum), então o round-trip
  inteiro roda com as classes de verdade. Suíte completa seguiu limpa (0 regressões).
- ✅ **OIDC genérico.** `Pwpush::Identity::OidcDiscoveryFetcher` busca o discovery document do
  issuer (`{issuer}/.well-known/openid-configuration`), validando que o `issuer` retornado bate
  com o configurado (exigência do próprio spec OIDC, não uma checagem extra inventada aqui --
  evita um mix-up attack apontando o client pra outro authorization server). `OidcAuthenticator`
  implementa Authorization Code flow na mão (não via `omniauth`/`omniauth_openid_connect`, mesma
  razão de `saml_authenticator.rb`: não travar toda página se o gem faltar) usando a gem real
  `jwt` (dependência explícita nova no Gemfile) pra verificar a assinatura do ID token via JWKS
  do IdP (RS256, `kid`-based, cacheado 1h em `Rails.cache`), mais `iss`/`aud`/`exp`/`nonce`. Ao
  contrário do AuthnRequest-ID do SAML (pode ser nulo, pra acomodar fluxo IdP-initiated), o
  `state` do OIDC aqui é sempre obrigatório -- não existe fluxo IdP-initiated em OIDC pra
  acomodar. Validado de ponta a ponta com um keypair RSA real gerado no próprio teste e um ID
  token assinado de verdade com a gem `jwt` (não precisa de fixture externa, diferente do SAML) --
  cobrindo assinatura inválida, `aud` errado, token expirado e replay de `nonce`, todos rejeitados
  de verdade. `JitProvisioner`/`ExternalIdentity`/`AuthenticationEvent` ganharam `"oidc"` como
  provider válido. Suíte completa seguiu limpa (0 regressões).
- ✅ **SCIM provisioning.** `/scim/v2/{Users,Groups}` (RFC 7643/7644), autenticado por um bearer
  token único pra instância (digest+hint em `AuthenticationSetting`, mesmo formato do token de
  API do próprio `User` -- raw token mostrado só uma vez, na regeneração). Resolve o motivo
  original do item: antes, uma conta removida no diretório só perdia acesso aqui no próximo
  login (LDAP/SAML/OIDC só provisionam/atualizam nesse momento); agora o IdP empurra o
  desprovisionamento direto, sem esperar ninguém logar. `User` ganhou `deactivated_at` (coluna
  própria, não o `:lockable` do Devise -- esse módulo só é incluído quando
  `Settings.enable_user_account_emails` está ligado, então depender dele faria o SCIM deactivate
  silenciosamente não fazer nada em instâncias sem SMTP configurado): bloqueia um login novo via
  `User#active_for_authentication?`, e termina uma sessão já aberta na próxima requisição via um
  `before_action` novo em `ApplicationController` (`EnforceAccountDeactivation`, mesmo desenho do
  `EnforceRequiredMfa` já existente). `DELETE` desativa em vez de destruir a conta (um `User#destroy`
  de verdade cascatearia `has_many :pushes, dependent: :destroy` -- apagar todo o histórico de
  pushes de alguém é um blast radius bem maior do que "essa pessoa não deveria mais ter acesso").
  Grupos SCIM mapeiam pra `Team`, com membership rastreada por um novo `Membership#source`
  (`"scim"`, junto de `"jit"` e `"manual"`) -- o sync de grupo do SCIM só cria/remove membership
  `"scim"`, nunca uma `"jit"` (do login LDAP/SAML/OIDC) ou `"manual"` (admin), mesma separação
  um-source-um-dono que já existia entre `"jit"` e `"manual"`. **Bug real encontrado e corrigido
  no caminho**: sem um parser de parâmetros registrado pra `application/scim+json` (o
  Content-Type que clientes SCIM de verdade -- Okta, Azure AD -- realmente enviam, não
  `application/json`), o Rails nunca populava `params` a partir do corpo da requisição: todo
  POST/PATCH/PUT chegaria com parâmetros vazios e seria rejeitado como "campo obrigatório
  faltando", mesmo com um payload SCIM perfeitamente válido. Corrigido registrando esse MIME type
  e seu parser em `config/initializers/scim_mime_type.rb`. Validado de ponta a ponta contra
  requisições HTTP reais (não unit tests isolados): create/find-by-filter/deactivate/reactivate
  de User, create/add/remove/replace de membership de Group, inclusive o caso "membership manual
  não é tocada pelo sync do SCIM". Suíte completa seguiu limpa (0 regressões).
- ✅ **Multi-IdP.** Novo modelo `SamlIdentityProvider` (tabela própria, não uma coluna a mais no
  singleton `AuthenticationSetting`) pra configurar SAML IdPs *adicionais* -- deliberadamente
  aditivo, não uma migração do SAML singleton existente pra dentro dessa coleção: o singleton
  Fase 3/4/5 (já pentestado, já validado com fixture assinada de verdade) continua existindo e
  funcionando exatamente como antes, nas mesmas rotas, com `Users::SamlSessionsController`
  intocado. Os nomes das colunas de `SamlIdentityProvider` são idênticos aos campos `saml_*` do
  singleton de propósito: `Pwpush::Identity::SamlAuthenticator` já recebia seu `setting` como um
  objeto duck-typed qualquer -- uma row dessa tabela nova funciona como substituto *drop-in*, com
  **zero mudança** nessa classe. Cada provider tem seu próprio slug, sua própria callback URL
  (`/users/auth/saml/providers/:slug/callback`) e seu próprio SLO callback -- tudo isso num
  controller novo e separado (`Users::SamlIdentityProviderSessionsController`), não um parâmetro
  opcional enxertado no controller do singleton, pela mesma razão de não arriscar código já
  validado/pentestado por uma duplicação de ~100 linhas. **Achado de design corrigido no
  caminho**: um NameID SAML só é único dentro do seu próprio IdP, não globalmente -- dois IdPs
  diferentes (o próprio exemplo do SPEC: duas empresas coligadas) poderiam coincidentemente
  atribuir o mesmo NameID a duas pessoas reais diferentes. `ExternalIdentity` ganhou
  `provider_key` (string, default `""` -- não `nil`, porque a maioria dos bancos trata dois
  `NULL` como nunca iguais num índice único, o que silenciosamente paralisaria a proteção que
  esse índice sempre existiu pra dar em toda identidade LDAP/OIDC/SAML singleton já existente) e
  o índice único trocou de `[provider, uid]` pra `[provider, provider_key, uid]`.
  `JitProvisioner` ganhou o kwarg opcional `provider_key:`, passado como o slug do provider.
  Mapeamento de grupo (`GroupMapping`) permanece global/compartilhado entre todos os providers
  (LDAP, SAML singleton, e cada SAML adicional) -- já era assim entre LDAP e o SAML singleton
  antes dessa mudança, então isso não é um corte de escopo novo, é a mesma semântica existente
  estendida. Admin UI própria em `/admin/saml_identity_providers` (CRUD + "Fetch metadata"),
  owner-only como `/admin/authentication`. Validado com o mesmo padrão de stub de
  `OneLogin::RubySaml::Response`/`SamlAuthenticator` que os outros testes de SAML já usavam (não
  precisou de fixture assinada nova, já que `SamlAuthenticator` em si não mudou): 404 por slug
  inexistente/desabilitado/sem metadata, botão por provider só aparece quando pronto, sessão
  escopada por slug, e o teste central da feature -- o mesmo NameID vindo de dois providers
  diferentes provisiona dois usuários locais diferentes. Suíte completa seguiu limpa (1407 runs,
  só os erros/falha já conhecidos e não relacionados).
- Deliberadamente fora de escopo por agora: RP-Initiated Logout pro OIDC (equivalente ao SLO do
  SAML) -- não estava na lista original de 4 itens da Fase 5, então não foi adicionado.

**Fase 5 completa** (os 4 itens originais: SLO, OIDC genérico, SCIM, Multi-IdP) em 2026-12-07,
nesta mesma sessão, cada um validado de ponta a ponta e commitado separadamente, sem regressões
em nenhum passo.

Diferente das Fases 1–4, esta não teve escopo/duração fechados no roadmap original ("sem data
fixa") — era uma lista de extensões pós-GA, não um próximo passo obrigatório. Teve seu início
condicionado a pelo menos uma validação real das Fases 0–4 ter acontecido (aconteceu: ver Fase 4).
SLO foi o mais natural de sequenciar primeiro por reaproveitar diretamente a infraestrutura SAML
já validada; os demais (SCIM, OIDC, Multi-IdP) foram, cada um, mudanças maiores de superfície
(novo protocolo/endpoint público, ou mudança de modelo de dados de singleton pra coleção), feitas
nesta mesma sessão, um por vez, com o mesmo padrão de validação real contra a VM de CI antes de
cada commit.

| Fase | Duração estimada | Pode paralelizar com |
|---|---|---|
| 0 — Spike | 1–2 sem | — |
| 1 — Teams & RBAC | 2–3 sem | — (bloqueia 2 e 3) |
| 2 — LDAP | 2–3 sem | Fase 3 |
| 3 — SAML | 2–3 sem | Fase 2 |
| 4 — Hardening | 1–2 sem | — (depende de 2 e 3) |
| 5 — Extensões | sem prazo | — |

**Total até GA (fases 0–4): ~8–13 semanas** com uma pessoa full-time, ou ~5–8 semanas com duas
pessoas rodando LDAP e SAML em paralelo nas fases 2/3.

## 7. Decisões abertas / riscos

Decisões fechadas em 2026-12-07 (removidas da lista de abertas, mantidas aqui como registro):
- ~~Config via arquivo vs. UI~~ → **UI de admin**, ver §4.6.
- ~~Contribuir pro upstream ou manter só no fork~~ → **abrir discussão/issue no upstream antes da
  Fase 1**, ver item 2 abaixo (ação, não mais decisão em aberto).

Ainda abertas:

1. **OIDC não está no pedido original** mas é quase "de graça" depois da Fase 3 (mesma stack
   `omniauth`) — decidir se entra como Fase 3.5 ou fica mesmo em "fase 5/backlog".
2. **Issue/discussão no upstream (`pglombardo/PasswordPusher`)**: decidido abrir antes de começar a
   Fase 1 (não é mais "se", é "quando/como") — pendente: redigir e efetivamente abrir a issue,
   contando sobre o trabalho (link para esta spec e para `dev/identity/` no fork), perguntando se a
   mantenedora tem interesse em discutir design antes de receber um PR grande, e se prefere
   RBAC/Teams no core ou como plugin/extensão. Tracked em [[project_pwpush_identity_rbac_spec]].
3. **Teams obrigatórias por padrão?** Decisão atual é "não" (tudo cai em `Default`, invisível para
   quem não precisa) — isso evita forçar complexidade em instalações pessoais/pequenas, que são a
   maioria dos usuários do pwpush hoje.
4. **Granularidade do `auditor`**: hoje definido como "vê tudo, edita nada"; pode precisar de
   variante "auditor só da própria team" dependendo do primeiro uso real.

## 8. Métricas de sucesso

- **Produto**: ao menos 1 instalação real (a sua, via Authentik) operando com LDAP **ou** SAML
  nativo do pwpush substituindo o forward-auth externo, sem regressão de segurança percebida.
- **Qualidade**: cobertura de specs ≥ 90% nos novos arquivos (`JitProvisioner`, policies, LDAP
  strategy, SAML controller).
- **Segurança**: zero achados críticos/altos no checklist de hardening da Fase 4.
- **Compatibilidade**: suíte de testes existente do pwpush (pré-feature) continua 100% verde após
  cada fase — nenhuma fase pode quebrar o comportamento atual para quem não habilita LDAP/SAML.
