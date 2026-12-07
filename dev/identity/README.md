# Ambiente de dev — LDAP + SAML (SPEC-0001, Fase 0)

Infraestrutura de identidade para desenvolver e testar as estratégias de login
LDAP e SAML descritas em [`docs/specs/0001-ldap-saml-sso-rbac.md`](../../docs/specs/0001-ldap-saml-sso-rbac.md).
Não inclui o pwpush em si — use o `.devcontainer/docker-compose.yml` da raiz do
repo para isso, ou `bin/dev`.

> **Onde isso está rodando de fato:** LXC dedicado `pwpush-identity-dev` (VMID
> `220`) no homelab Proxmox do autor, nó `desktop`, IP `192.168.0.220`. Troque
> `localhost` pelo IP da máquina onde o `docker compose up` rodar — os
> comandos abaixo assumem que você está *na mesma máquina* que subiu a stack
> (ex. via `ssh root@192.168.0.220`), não na sua máquina local.

## Subir o ambiente

```bash
cd dev/identity
cp .env.example .env
# edite .env e preencha as senhas/segredos (ver comentários no arquivo)
docker compose up -d
```

Serviços expostos:

| Serviço | URL/endereço | Observação |
|---|---|---|
| OpenLDAP | `ldap://localhost:389` | Dados de teste carregados automaticamente (ver `ldap/bootstrap/01-pwpush.ldif`) |
| phpLDAPadmin | http://localhost:8081 | Login: `cn=admin,dc=pwpush,dc=test` / `LDAP_ADMIN_PASSWORD` |
| Authentik | http://localhost:9000 | IdP SAML de referência |

> Nota de implementação: a imagem de LDAP é `bitnamilegacy/openldap` (não
> `osixia/openldap`, que trava no boot sob LXC não-privilegiado + Docker
> aninhado — ver comentários no `docker-compose.yml` e o motivo completo na
> memória `feedback_docker_lxc_image_choice`). Ela escuta internamente em
> `1389`/`1636`, mapeado aqui para as portas "padrão" `389`/`636` no host.

## Dados de teste no LDAP

Estrutura em `dc=pwpush,dc=test` (ver o LDIF para o detalhe completo):

| Usuário | Senha | Grupo LDAP | Deve mapear para |
|---|---|---|---|
| `alice` | `TestLdap123!` | `pwpush-xpto` | Team **XPTO**, role `member` |
| `bob` | `TestLdap123!` | `pwpush-qwerty` | Team **QWERTY**, role `member` |
| `carol` | `TestLdap123!` | `pwpush-owners` | `instance_role: owner` |

Conta de bind da aplicação (usada só para *search*, nunca para autenticar
humanos): `cn=svc_pwpush,ou=service-accounts,dc=pwpush,dc=test` / `TestLdapBind123!`.

Validação manual rápida (requer `ldap-utils` no host):

```bash
# bind de serviço + busca de um usuário
ldapsearch -x -H ldap://localhost:389 \
  -D "cn=svc_pwpush,ou=service-accounts,dc=pwpush,dc=test" -w TestLdapBind123! \
  -b "ou=people,dc=pwpush,dc=test" "(uid=alice)"

# bind DIRETO do usuário (é isto que a estratégia LDAP do pwpush vai fazer
# para validar a senha — ver SPEC-0001 §4.4)
ldapwhoami -x -H ldap://localhost:389 \
  -D "uid=alice,ou=people,dc=pwpush,dc=test" -w TestLdap123!
```

## Configurar o Authentik como IdP SAML (passos manuais, uma vez)

Isto é equivalente, em espírito, ao passo manual de "gerar token do outpost"
que já existia na PoC anterior (Authentik não tem um jeito trivial de
provisionar Provider/Application via variável de ambiente nesta versão) —
não é um problema de infra, é esperado.

> **Status: concluído** (2026-12-07), via browser automation. Os passos abaixo
> refletem o que foi efetivamente configurado — incluindo uma simplificação
> descoberta no caminho (ver nota no passo 5).

1. Abra http://192.168.0.220:9000/setup/ e crie o usuário `akadmin`
   (e-mail/senha gerados e salvos em `.env`, fora do git).
2. **Directory → Groups**: criados os grupos `xpto` e `qwerty` (espelhando os
   grupos LDAP, para o teste de SAML não depender do LDAP rodando também).
3. **Directory → Users**: criados dois usuários de teste internos,
   `alice-saml` (grupo `xpto`, e-mail `alice-saml@pwpush.test`) e `bob-saml`
   (grupo `qwerty`, e-mail `bob-saml@pwpush.test`) — o `NameID` do assertion
   usa esse e-mail.
4. **Applications → Providers → Create → SAML Provider**:
   - Name: `pwpush-dev`
   - Authorization Flow: `default-provider-authorization-implicit-consent`
     (sem tela de consentimento — ambiente de dev, não produção)
   - ACS URL: `https://pushes.pwpush.test/users/auth/saml/callback`
     (placeholder — é a rota que a Fase 3 da SPEC-0001 vai implementar;
     ajuste aqui se o domínio de dev for outro)
   - Audience / SP Entity ID: `https://pushes.pwpush.test`
   - NameID Property Mapping: `authentik default SAML Mapping: Email`
5. **Property Mappings** do Provider: os 7 mappings padrão do Authentik já
   vêm selecionados por padrão, **incluindo** `authentik default SAML
   Mapping: Groups` (atributo `http://schemas.xmlsoap.org/claims/Group`) —
   **não foi necessário criar uma expressão customizada** como o plano
   original previa. Validado via aba **Preview** do Provider (ver checklist
   abaixo): para `alice-saml`, o atributo `Group` retorna `xpto` corretamente
   sem nenhuma configuração extra.
6. **Applications → Applications → Create → "with Existing Provider"**:
   aplicação `pwpush-dev` associada ao Provider `pwpush-dev` (o wizard
   "with New Provider" criaria um Provider duplicado — use a opção
   "with Existing Provider" no dropdown ao lado do botão "New Application").
7. Metadata URL do Provider (**Applications → Providers → pwpush-dev →
   Metadata → Copy download URL**), EntityID/Issuer:
   `http://192.168.0.220:9000/application/saml/pwpush-dev/metadata/` — é o
   valor que vai em `Settings.authentication.saml.idp_metadata_url` quando a
   Fase 3 estiver pronta para ser testada contra este ambiente.

## Critério de saída da Fase 0 (checklist)

- [x] `docker compose up -d` sobe sem erro nos 5 serviços.
- [x] `ldapwhoami` com `alice`/`TestLdap123!` retorna o DN dela (bind direto ok).
- [x] `ldapsearch` com a conta de serviço lista `memberOf`/grupo de `alice` e `bob`.
- [x] Application SAML `pwpush-dev` criada no Authentik, metadata URL acessível.
- [x] Mapping de `groups` no assertion retorna `["xpto"]` para o usuário de
      teste daquele grupo — confirmado via aba **Preview** do Provider
      (`Applications → Providers → pwpush-dev → Preview`, usuário
      `alice-saml`): atributo `Group` = `xpto`.

**Fase 0 concluída em 2026-12-07.**

## Encerrar / limpar

```bash
docker compose down -v   # remove também os volumes (dados de teste são recriados do LDIF)
```
