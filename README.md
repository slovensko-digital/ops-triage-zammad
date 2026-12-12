# OPS Triage Zammad

## Local development

```
docker compose up -d --build
```

- Triage: http://localhost:8080 (`admin@example.org` / `PASSword123`). The first start runs `zammad-init`, which takes a few minutes.
- Volunteer (agent): `dobrovolnik@example.org` / `PASSword123`. The portal's `responsible_subjects:activate_basic` assigns municipalities to them, using the admin's `ADMIN_API_TOKEN`. `zammad-dev-setup` creates both (`dev/setup_users.rb`).
- More volunteers with no municipality yet, to hand a 700 trigger over to: `jana.zelena@example.org`, `marek.kovac@example.org` and `eva.horvathova@example.org`, same password.
- Mailpit: http://localhost:8025. Every email Triage sends lands here, never in a real inbox (`dev/mail_catcher.rb`, mounted by `docker-compose.yml` only). Trigger emails (e.g. to responsible subjects) need an email channel, `zammad-dev-setup` sets it up (`dev/setup_mail.rb`).
- Settings come from `.env.sample`, put local overrides into `.env`.
- The portal calls Triage with `API_TOKEN`. Triage calls the portal on the host at `http://host.docker.internal:3000` (webhooks signed with `WEBHOOK_SECRET`, responsible subject search). The ops-portal `.env.sample` has the same values.

One stack runs with 1.5 GB of Docker Desktop memory, a second Zammad (e.g. a Backoffice) or Elasticsearch needs more (Settings → Resources). When memory runs out, Zammad containers exit with code 137.

To click through together with the portal, follow "Run the stack locally" in the [ops-portal README](https://github.com/slovensko-digital/ops-portal#run-the-stack-locally). The portal's `bin/ops` starts Triage with `docker-compose.ops-postgres.yml`: instead of its own `zammad-postgresql`, Triage then keeps its database `ops_triage_development` in the portal's Postgres, next to the portal's and the Backoffices' databases (`postgresql://ops:ops@localhost:5432/ops_triage_development`). A worktree environment of the portal (`bin/worktree`) has a database of its own, `bin/ops` passes it in `OPS_POSTGRES_DB`, and its own compose project `ops-triage-zammad-<environment>`. Plain `docker compose up` keeps its own Postgres, so the data of the two is not shared.

To change Triage together with the portal, work in an environment of the portal's `bin/worktree` ("Work on several branches at once" in the [ops-portal README](https://github.com/slovensko-digital/ops-portal#work-on-several-branches-at-once)): `bin/worktree new <branch> --triage`, or `bin/worktree add triage` later, makes a worktree of this repo on the portal's branch, and `bin/ops up --build` there builds Triage from it. Use the same branch name in both repos, the PR preview needs it too.

## Tests

The tests in `test/` (Minitest, the Zammad image has no RSpec) run inside a running Triage, which mounts the folder at `/opt/ops-test`. Each test is rolled back, so the database keeps nothing. The Fresh install workflow runs them on every pull request.

```
docker compose exec -T zammad-railsserver bundle exec rails r /opt/ops-test/run.rb
docker compose exec -T zammad-railsserver bundle exec rails r /opt/ops-test/run.rb -n /value_completion/
```

## Opsi API

Opsi, the team's Slack assistant ([slovensko-digital/opsi-bot](https://github.com/slovensko-digital/opsi-bot)), reads tickets through a private API, so it can tell whether something went wrong on a ticket or there is a bug. It takes `OPSI_API_TOKEN` as a Bearer header (`zammad/app/controllers/ops/opsi/`, routes in `zammad/config/routes/ops_opsi.rb`):

| Endpoint | Returns |
|---|---|
| `GET /api/v1/opsi/tickets/:id` | A ticket: its state and fields, articles, history, users and links (`Ops::Opsi::TicketReport`) |
| `GET /api/v1/opsi/tickets/by_number/:number` | The same by number, e.g. `T-0123`, `R-0123` |
| `GET /api/v1/opsi/triggers/:id` | A trigger: when it fires, its conditions and actions (`Ops::Opsi::RuleReport`) |
| `GET /api/v1/opsi/schedulers/:id` | A scheduler, the same plus its time plan and last run |

Only IDs, states and dates: never a person's name, an email address or text a person wrote (title, description, address, article bodies, recipients), and not the names of triggers, which are free text too. Users are IDs with their kind (`agent`, `customer`, `responsible_subject`, `portal`, `system`), roles and organization. A history entry keeps its values only for the attributes in `HISTORY_VALUES`, so a new custom field stays hidden until it is added there. The same for rules: their conditions and actions keep a value only for the attributes in `SHOWN_ATTRIBUTES` (IDs and select keys), any other value (a title, a tag, an email's subject and body, a user's name) is `[hidden]`. A change made by a trigger or scheduler names it as `source` (type and ID). `links` points to the portal issue (`ops_issue_identifier`) and the linked tickets: a triage ticket (T-), its resolution ticket (R-) and the verification tickets of its updates (U-). A verification ticket's `ops_issue_identifier` is the update's ID: it comes as `portal_update`, and its `portal_issue` is the issue of the T- or R- ticket it is linked to.

## First time deployment

```
# Elasticsearch setup and deploy
kamal accessory boot elastic -d staging
kamal elastic_init_users -d staging
kamal accessory boot kibana -d staging

# Zammad deploy
kamal deploy -d staging
```

## Kamal

Copy `.env` to `.env.staging` file and set the variables.

Other required ENVs:
```
KAMAL_REGISTRY_USERNAME
KAMAL_REGISTRY_PASSWORD
```

E.g. set personal registry secrets in your `~/.bash_profile`:
```
export KAMAL_REGISTRY_PASSWORD=...
export KAMAL_REGISTRY_USERNAME=...
```

## S3 config

Set `S3_URL` env if S3 should be used for storage. Otherwise, database is used by default.
```
S3_URL=https://<access_key_id>:<access_key_secret>@s3.<region>.amazonaws.com/<bucket_name>?region=<region>&force_path_style=true
```

## Add Backoffice to Elasticsearch

```
kamal elastic_add_backoffice -d staging
```

You will be prompted for username and password. The script will then create user `username` with given password, and role `username` with access to `username-index*` indicies.
