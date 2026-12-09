# PAD Lab4 – Context & Progress (citește asta primul într-un chat nou)

> Ghidul de comenzi și explicațiile structurate sunt în **`DOCUMENTATIE.md`**. Mașina EC2 poate fi OPRITĂ (verifică `bash ./deploy/ec2.sh status`); comenzi: `ec2.sh up|start|stop|status|allow-my-ip|down`.

> Fișier de context pentru orice chat/agent care continuă lucrul. Actualizează-l la fiecare pas încheiat.

## Sarcina (Lab4 PAD – "Facem deploy undeva")
Scară de note:
- **5-6**: frontend simplu pe GitHub Pages, verificat printr-un commit.
- **7**: + 5 unit tests + 5 integration tests; la `git push` rulează toate testele, dacă pică push-ul este blocat (hook pre-push).
- **8 (ținta noastră acum)**: tot Lab3 (SmartProxy) deployat în cloud (de preferat Azure, merge și AWS). Fiecare microserviciu are adresa lui. Unele cloud-uri nu permit gateway-ul propriu, de verificat.
- **9**: + testele rulate/integrate pentru varianta din cloud.
- **10**: + MCP server (v2) cu tool-uri (descrieri + parametri), agentul se conectează la el (ex: "dă-mi toate cărțile" → tool `get_all_books`). MCP local, request textual din agent. Se arată infrastructura cloud cu adresa fiecărui microserviciu.

## Mediul
- Director de lucru: `D:\Edward\Documents\Lectii\PAD\SmartProxy` (repo git). Acest fișier e în rădăcina repo-ului.
- Repo propriu: https://github.com/CroniiDragon/CloudSmartProxy (`origin`). Repo-ul sursă Lab3 e `upstream` (doar citire, NU facem push acolo).
- Sursă Lab3: https://github.com/IonutSuduc/SmartProxy (autor original IonutSuduc; noi lucrăm pe clonă/fork propriu, NU facem push în repo-ul lui).
- Unelte pe mașină: dotnet **9.0.302** (proiectul cere **net10.0** → trebuie SDK 10), docker 28.3, az CLI (instalat), node 24, git. `gh` lipsește.
- Windows + PowerShell/Git Bash.

## Analiza Lab3 (SmartProxy)
Soluție .NET 10 cu 3 proiecte + infrastructură Docker Compose:
- **Common** – model `Book` (Id Guid, Title, Author, PublishedYear, Pages, Genre).
- **BookAPI** – REST API ASP.NET (`/api/book` GET/POST/PUT/DELETE, `/api/book/{id}`), MongoDB (`MongoRepository`), JSON+XML, `/health` (ping Mongo), se înregistrează singur în **Consul** (`ConsulRegistrationService`).
- **Proxy** – gateway custom (NU Ocelot efectiv, deși pachetul e referențiat), un singur `app.Run` middleware:
  - GET: cache-aside în **Redis** (`X-Cache: HIT/MISS`, `X-Served-By`), forward către instanță cu **circuit breaker** (`CircuitBreakerRegistry`), 503 dacă nu există instanță.
  - POST/PUT/DELETE: `WriteSyncService.BroadcastAsync` scrie pe TOATE instanțele (fiecare cu Mongo propriu); cele indisponibile → coadă în Redis (`RedisWriteQueue`), reluate de `ReplayService` (BackgroundService) când revin.
  - `InstanceRegistry` ia instanțele din Consul (`Consul:Address`, default `http://consul:8500`), serviciul `bookapi`.
  - Suport XML/JSON prin header `Accept` / `Content-Type` (`BookBody`).
- **docker-compose.yml**: consul, redis, proxy (9000→8080), bookapi1/2/3 (5032-5034), mongodb1/2/3. `Populate-Books.ps1` încarcă cărți prin proxy (`http://localhost:9000/api/book`).
- Nu există niciun test în repo.

## Probleme/riscuri pentru cloud
1. **Consul** nu se potrivește natural cu Azure Container Apps (agent dev, health-check pe adrese interne). Variante: (a) înlocuim descoperirea cu listă statică de URL-uri (env var `BookApi__Instances`) + health-check `/health` făcut de proxy; (b) rulăm Consul ca container în cloud.
2. **3 × MongoDB** → în cloud: Azure Cosmos DB for MongoDB (vCore/free tier) sau MongoDB Atlas free (3 baze/colecții separate), sau 3 containere mongo cu volum.
3. **Redis** → Azure Cache for Redis (scump) sau container redis în Container Apps (ieftin, ok pentru lab).
4. Adrese: Container Apps dă fiecărui app propriul FQDN → cerința "fiecare microserviciu cu adresa lui" e satisfăcută.
5. SDK local .NET 9 vs proiect net10.0 → instalăm SDK 10 (sau rulăm build în Docker/CI).
6. Contul Azure: verificăm credit student (Azure for Students) și `az login`.

## PLAN (ținta: nota 8, apoi 9 și 10)
Legendă: [ ] de făcut · [x] făcut

### Faza 0 – Pregătire
- [x] 0.1 Clonat Lab3, analizat, scris acest fișier.
- [x] 0.2 Repo propriu CroniiDragon/CloudSmartProxy conectat ca `origin`; Lab3 vechi ca `upstream`.
- [x] 0.3 Lab3 verificat local cu Docker (vezi jurnal). SDK 10 încă neinstalat (necesar doar pentru `dotnet test` în Faza 3).
- [ ] 0.4 `az login`, alegere subscription, resource group `rg-pad-lab4`, regiune (ex. westeurope / northeurope).

### Faza 1 – Adaptări pentru cloud (cod)
- [x] 1.1 Descoperire statică implementată în `InstanceRegistry`: dacă `BookApi__Instances=id=url,id=url` e setat → listă statică + health-check HTTP `/health` (la fiecare 1s din ReplayService); altfel Consul ca înainte.
- [x] 1.2 BookAPI: Consul devine opțional (înregistrare doar dacă `ServiceDiscovery__ConsulAddress` nu e gol). Mongo: `MongoDbSettings__ConnectionString` și `MongoDbSettings__DatabaseName` din env (deja suportat) → câte o bază logică per instanță în cloud.
- [x] 1.3 Proxy: `Redis__ConnectionString` deja din env (format StackExchange suportă `host:port,password=...,ssl=true`); lista instanțelor din `BookApi__Instances`. De făcut mai târziu: CORS pe proxy pentru frontend GitHub Pages; atenție la timeout 2s al HttpClient la cold start în cloud.
- [x] 1.4 Verificat local cu `docker-compose.static.yml` (vezi jurnal). Comanda: `docker compose -f docker-compose.yml -f docker-compose.override.yml -f docker-compose.static.yml up -d` (cu `COMPOSE_PARALLEL_LIMIT=1` la build).

### Faza 2 – Deploy în cloud (nota 8) — FĂCUT pe AWS EC2 (nu Azure)
- [x] 2.1 Azure Container Registry (ACR) + build/push imagini `bookapi` și `proxy`.
- [x] 2.2 Container Apps Environment.
- [x] 2.3 Baze de date Mongo (3) + Redis în cloud.
- [x] 2.4 Deploy `bookapi1/2/3` (ingress intern sau extern, fiecare cu FQDN propriu).
- [x] 2.5 Deploy `proxy` (ingress extern) – punctul de intrare.
- [x] 2.6 Populare cu `Populate-Books.ps1 -ProxyUrl https://<proxy-fqdn>/api/book`, test GET/POST/PUT/DELETE, cache HIT/MISS, oprit o instanță → circuit breaker + replay.
- [x] 2.7 Script reproductibil `deploy/ec2.sh up|status|down` + adrese în secțiunea "Deploy curent" de mai jos.

### Faza 3 – Teste (nota 7 + 9)
- [x] 3.1 Proiect `Tests` (xUnit, net10.0): 8 unit (`BookBody`, `CircuitBreakerRegistry`, `RedisBookCache.KeyFor`, `InstanceRegistry.ParseInstances`) + 5 integration (`WebApplicationFactory<BookController>` pe BookAPI cu repository în memorie, fără Mongo). Rulare: `dotnet test Tests/Tests.csproj`. 13/13 trec. NOTĂ: nu folosi `WebApplicationFactory<Program>` — `Program` e ambiguu între BookAPI și Proxy.
- [x] 3.2 Hook `.githooks/pre-push` rulează `dotnet test`, blochează push-ul la fail (verificat: exit 1 cu test stricat). Activare după clone: `git config core.hooksPath .githooks`.
- [x] 3.3 (nota 9) 5 teste pe cloud în `Tests/Cloud/` (`[CloudFact]`: se rulează doar dacă `CLOUD_PROXY_URL`/`CLOUD_BOOKAPI_URLS` sunt setate; altfel sărite, deci hook-ul rămâne offline). Rulare: `./deploy/test-cloud.sh` (ia IP-ul din EC2). Test reziliență: `./deploy/resilience-test.sh`. CI: `.github/workflows/ci.yml` (GitHub Actions rulează testele la push/PR). CD (deploy automat) NU e făcut intenționat (ar cere chei AWS în GitHub).
- [ ] 3.4 (nota 5-6, dacă se cere separat) mini frontend pe GitHub Pages (listă de cărți apelând proxy-ul din cloud, necesită CORS pe proxy).

### Faza 4 – MCP (nota 10)
- [ ] 4.1 MCP server local (v2 / ultima specificație; SDK oficial C# `ModelContextProtocol` sau TypeScript) cu tool-uri: `get_all_books`, `get_book_by_id`, `create_book`, `update_book`, `delete_book`, `search_books` – fiecare cu descriere clară și parametri tipați.
- [ ] 4.2 Conectat la un agent (Claude Code / Codex) ca "connector"; demo: "dă-mi toate cărțile".
- [ ] 4.3 Pagină/README cu infrastructura cloud și adresele fiecărui microserviciu pentru prezentare.

## Jurnal (ce s-a făcut, în ordine)
- 2026-12-08: clonat https://github.com/IonutSuduc/SmartProxy în `PAD\SmartProxy`, analizat arhitectura, creat fișierul de context și planul.

- 2026-12-08: Pornit Docker Desktop. `docker compose up -d --build` a EȘUAT cu `image bookapi:latest already exists` (bookapi1/2/3 au același tag, build paralel → coliziune). Fix: `COMPOSE_PARALLEL_LIMIT=1 docker compose build` apoi `docker compose up -d`. Toate cele 9 containere rulează.
- 2026-12-08: Populate-Books.ps1 se rulează cu `powershell -ExecutionPolicy Bypass -File Populate-Books.ps1` (execution policy blochează scriptul altfel). Rezultat: 30/30 cărți; fiecare instanță (5032/5033/5034) are 30 de cărți (broadcast OK); proxy: `X-Cache` MISS apoi HIT, `X-Served-By` prezent, XML prin `Accept: application/xml` OK.
- Porturi locale: proxy 9000, bookapi 5032-5034, consul UI 8500, redis 6379, mongo 27018-27020.

- 2026-12-08: Test reziliență local OK: cu bookapi2 oprit, PUT prin proxy → 200, cartea e pe bookapi1/3, GET prin proxy → 200 (servit de bookapi1); după `docker start` bookapi2 primește cartea în ~5s (replay din coada Redis). DELETE prin proxy → 204 pe toate. Postman instalat (winget).
- 2026-12-08: Azure: utilizatorul NU are cont încă (student) → trebuie creat Azure for Students (vezi pașii în chat/Faza 0.4).
- 2026-12-08: Azure for Students a eșuat pentru isa.utm.md ("nu s-a putut verifica identificatorul universității"), apoi cu Gmail "Нет доступа" (browser avea VPN activ). Rămâne de încercat fără VPN/incognito, sau Azure free cu card, sau AWS (credit ~100-200 USD, cere card), sau întrebat profesorul. Cloud-ul final încă NEales.
- 2026-12-08: Faza 1 făcută și testată local în mod static (fără Consul): 31 cărți prin proxy, oprit bookapi3 → PUT 200, GET servit doar de bookapi1/2, după start bookapi3 primește cartea în ~6s. Fișier nou: `docker-compose.static.yml`. Modificate: `Proxy/Sync/Services/InstanceRegistryService.cs`, `BookAPI/Program.cs`.
- 2026-12-08: Instalat .NET SDK 10.0.404 (winget). Faza 3.1 + 3.2 făcute (vezi mai sus). Azure for Students nu merge pentru UTM (lista de universități nu apare nici în Edge); așteptăm răspunsul profesorului sau cont Azure free cu card.
- 2026-12-09: GitHub Student Pack respins (cere 2FA + nume complet în billing). Utilizatorul a ales să meargă pe **AWS** (Azure for Students imposibil pentru UTM). Cont AWS creat: Free plan, 100 USD credit, 183 zile (până 2027-06-09), consolă `eu-north-1` (Stockholm). AWS CLI 2.43.4 instalat (`C:\Program Files\Amazon\AWSCLIV2\aws.exe`). De verificat: ce servicii de containere (App Runner / ECS Fargate / Lightsail) permite Free plan; altfel EC2 + docker compose sau upgrade la plan plătit (credit rămâne).
- 2026-12-09: `aws login` făcut (rol AccountFullAccessRole, cont 469144744660, regiune eu-north-1; sesiune temporară, se reface cu `aws login`). App Runner NU există în eu-north-1. TEST: serviciu Lightsail container nano creat cu nginx pe Free plan → a mers (URL HTTPS public în ~3 min), apoi șters. Concluzie: Lightsail containere sunt permise pe planul gratuit. Plan: proxy (+ redis sidecar) și bookapi1/2/3 ca 4 servicii Lightsail cu URL propriu; Mongo = Atlas M0 (3 baze) sau sidecar. Imaginile se încarcă cu `aws lightsail push-container-image` (necesită plugin lightsailctl).
- 2026-12-09: Lightsail: 2 servicii create apoi limită de cont ("maximum limit of Lightsail Container Services", probabil 2) → abandonat, servicii șterse, script șters. DECIZIE: **AWS EC2**, o singură mașină cu docker compose (Lab3 neschimbat, mod static fără Consul).
- 2026-12-09: Deploy EC2 făcut cu `deploy/ec2.sh up`: Ubuntu 24.04, `c7i-flex.large` (4 GB, free-plan eligible), disc 30 GB, security group `pad-lab4` (22 doar IP-ul utilizatorului; 9000, 5032-5034, 8500 public), cheie SSH `~/.ssh/pad-lab4.pem`. `deploy/ec2-userdata.sh` (cloud-init) instalează Docker, clonează repo-ul în `/opt/app` și rulează `docker compose -f docker-compose.yml -f docker-compose.override.yml -f docker-compose.static.yml -f docker-compose.cloud.yml up -d` (nume containere: `app-<serviciu>-1`). ACTUALIZARE: acum rulează în MOD CONSUL (vezi jurnal), fără `docker-compose.static.yml`.
- 2026-12-09: Verificat în cloud: /health 200 pe toate 3 instanțele, populare 30/30 prin proxy, 30 cărți pe fiecare instanță, X-Cache HIT, test reziliență (stop app-bookapi2-1 → PUT 200, GET servit de bookapi1/3, după start primește cartea în ~4s).
- 2026-12-09: Trecut în cloud pe **Consul** (ca local): `docker compose down` + `up -d` cu `docker-compose.yml + override + cloud` (fără static). Consul vede bookapi1/2/3 `passing`, proxy-ul nu mai loghează "Descoperire statică", 30 cărți păstrate în volumele Mongo. Test reziliență cu Consul: stop bookapi2 (se deregistrează singur) → PUT 200, GET doar bookapi1/3, start → cartea ajunge pe bookapi2 în ~4s, Consul îl vede din nou `passing`. Securitate: port 8500 restricționat la IP-ul utilizatorului (înainte era 0.0.0.0/0, oricine putea înregistra servicii false). `ec2-userdata.sh` actualizat să pornească direct în modul Consul. Modul static rămâne disponibil (`docker-compose.static.yml`).
- 2026-12-09: Nota 9: 5 teste cloud (lista, health pe cele 3 instanțe, replicare PUT→toate instanțele→DELETE, cache MISS/HIT + X-Served-By, XML prin Accept) → 5/5 trec pe 16.171.44.184. Adăugat CI GitHub Actions și `deploy/resilience-test.sh`.
- 2026-12-09: **CD pull-based** adăugat: `deploy/auto-deploy.sh` rulează pe EC2 din `/etc/cron.d/pad-deploy` la fiecare 2 min: `git fetch`, dacă `origin/main` e nou ȘI CI-ul (GitHub Actions, API public) = success → `git reset --hard`, `docker compose build` + `up -d`; dacă CI pică sau nu s-a terminat, nu face nimic. Log pe mașină: `/var/log/pad-deploy.log`. Fără secrete în GitHub, fără port nou deschis (de ce nu push-SSH: portul 22 e doar pentru IP-ul utilizatorului). Mașinile noi primesc cron-ul din `ec2-userdata.sh`. Flux complet: git push → hook local (teste) → GitHub CI (teste) → EC2 se actualizează singur în ≤ ~4 min.

## Deploy curent (AWS, eu-north-1)
IP public al mașinii (se schimbă dacă mașina e oprită/pornită sau recreată; vezi `./deploy/ec2.sh status`): **16.171.44.184**
| Serviciu | Adresă |
|---|---|
| Proxy (gateway) | http://16.171.44.184:9000/api/book |
| BookAPI 1 | http://16.171.44.184:5032/api/book |
| BookAPI 2 | http://16.171.44.184:5033/api/book |
| BookAPI 3 | http://16.171.44.184:5034/api/book |
| Consul UI (folosit pentru service discovery; portul 8500 deschis DOAR pentru IP-ul utilizatorului din security group — dacă ți se schimbă IP-ul, actualizează regula în EC2 → Security Groups → pad-lab4) | http://16.171.44.184:8500 |
Cost: ~2 USD/zi din creditul AWS cât rulează mașina. **Oprire consum: `./deploy/ec2.sh down`** (șterge mașina, SG, cheia). Nu apăsa "Upgrade plan" în AWS.

## Decizii luate
- Cloud ales: AWS (nu Azure).
- Mongo în cloud: decizie lăsată pe Claude → se alege Cosmos DB for MongoDB / Atlas free cu 3 baze logice (de confirmat după ce există contul Azure).
(nimic încă – de completat: cloud = Azure?, descoperire servicii, tip DB în cloud, repo propriu)
