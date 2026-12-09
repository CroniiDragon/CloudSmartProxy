# Documentație – Lab4 PAD: SmartProxy în cloud (AWS)

Ghid pentru oricine (inclusiv tu, peste o lună) care vrea să înțeleagă **ce s-a făcut, de ce, și ce comenzi rulezi** când ai nevoie să pornești, oprești sau verifici ceva.

> Pentru istoricul detaliat al deciziilor (ce a eșuat, ce am încercat) vezi și `CONTEXT.md`.

---

## Cuprins
1. [Pe scurt](#1-pe-scurt)
2. [Arhitectura](#2-arhitectura)
3. [Ce s-a făcut, pas cu pas, și de ce](#3-ce-s-a-făcut-pas-cu-pas-și-de-ce)
4. [Ghid de comenzi (cheat sheet)](#4-ghid-de-comenzi-cheat-sheet)
5. [Cum funcționează CI/CD](#5-cum-funcționează-cicd)
6. [Costuri și securitate](#6-costuri-și-securitate)
7. [Probleme frecvente](#7-probleme-frecvente)
8. [Ce a rămas de făcut](#8-ce-a-rămas-de-făcut)
9. [Glosar](#9-glosar)

---

## 1. Pe scurt

| Ce | Valoare |
|---|---|
| Aplicația | **SmartProxy** (Lab3): un API de cărți cu gateway propriu, cache, circuit breaker și replicare pe 3 instanțe |
| Repo | https://github.com/CroniiDragon/CloudSmartProxy |
| Cloud | **AWS**, regiunea `eu-north-1` (Stockholm), o mașină virtuală **EC2** numită `pad-lab4` |
| Cum rulează | `docker compose` pe mașină: 9 containere (proxy, 3 × BookAPI, 3 × MongoDB, Redis, Consul) |
| Teste | 8 unit + 5 integration (locale) + 5 pe cloud |
| Automatizări | hook `pre-push` (local), CI (GitHub Actions), CD (mașina se actualizează singură) |
| Stare mașină | verifică cu `./deploy/ec2.sh status` (poate fi **oprită** ca să nu consume credit) |

### Notele din laborator și unde ești
| Notă | Cerință | Stare |
|---|---|---|
| 5-6 | frontend simplu pe GitHub Pages | **nefăcut** |
| 7 | 5 unit + 5 integration, blocare push dacă pică | **făcut** (secțiunea 3.5) |
| 8 | Lab3 în cloud, fiecare microserviciu cu adresa lui | **făcut** pe AWS EC2 |
| 9 | teste și pentru versiunea din cloud | **făcut** (secțiunea 3.9) |
| 10 | server MCP cu tool-uri | **nefăcut** |

---

## 2. Arhitectura

```mermaid
flowchart LR
    U[Client / Postman / browser] -->|":9000"| P[Proxy<br/>gateway propriu]
    P --> R[(Redis<br/>cache + coadă scrieri)]
    P -->|"citire: round-robin<br/>scriere: pe toate"| A1[BookAPI 1<br/>:5032]
    P --> A2[BookAPI 2<br/>:5033]
    P --> A3[BookAPI 3<br/>:5034]
    A1 --- M1[(MongoDB 1)]
    A2 --- M2[(MongoDB 2)]
    A3 --- M3[(MongoDB 3)]
    A1 -.înregistrare + health.-> C[Consul<br/>:8500]
    A2 -.-> C
    A3 -.-> C
    P -.întreabă ce instanțe sunt vii.-> C
```

Totul rulează pe **o singură mașină EC2**, în containere Docker. Fiecare serviciu are propria adresă prin port diferit:

| Serviciu | Port | Rol |
|---|---|---|
| Proxy (gateway) | 9000 | punctul de intrare; cache Redis, circuit breaker, scrie pe toate instanțele, coadă + replay pentru instanțe căzute |
| BookAPI 1 / 2 / 3 | 5032 / 5033 / 5034 | API-ul de cărți, fiecare cu baza lui MongoDB |
| Consul | 8500 | registru de servicii (service discovery) + health check |
| Redis, MongoDB | doar intern | cache/coadă, respectiv date |

**Adresa IP a mașinii se schimbă** când o oprești și o pornești. Afli IP-ul curent cu `./deploy/ec2.sh status`.

---

## 3. Ce s-a făcut, pas cu pas, și de ce

### 3.1 Clonat și analizat Lab3
- **Ce:** `git clone` din repo-ul lui IonutSuduc, citit codul și `docker-compose.yml`.
- **De ce:** trebuia înțeles ce rulează înainte de a-l muta în cloud.
- **Concluzie:** există un gateway propriu (`Proxy`), 3 instanțe `BookAPI`, 3 MongoDB, Redis și Consul, dar niciun test.

### 3.2 Rulat local în Docker
- **Ce:** `docker compose up`, apoi `Populate-Books.ps1` (30 cărți).
- **De ce:** să știm că funcționează *înainte* de cloud; altfel nu știm dacă o problemă e a codului sau a cloud-ului.
- **Două probleme de mediu rezolvate:** build-ul paralel dădea `image already exists` (soluție: `COMPOSE_PARALLEL_LIMIT=1`), iar scriptul PowerShell era blocat de execution policy (soluție: `-ExecutionPolicy Bypass`).

### 3.3 Repo propriu pe GitHub
- **Ce:** `origin` = `CroniiDragon/CloudSmartProxy`; repo-ul original rămâne `upstream` (doar citire).
- **De ce:** nu facem push în repo-ul altcuiva.

### 3.4 Adaptări de cod pentru cloud (Faza 1)
- **Ce:** proxy-ul poate primi instanțele fie de la **Consul** (ca înainte), fie dintr-o **listă statică** în variabila `BookApi__Instances`. În BookAPI, înregistrarea în Consul e acum opțională.
- **De ce:** Consul nu se potrivește la toate platformele cloud (adrese dinamice, HTTPS). Lista statică ne-a lăsat să testăm ușor, iar apoi am revenit la Consul pe EC2, ca local.
- **Fișiere:** `Proxy/Sync/Services/InstanceRegistryService.cs`, `BookAPI/Program.cs`, `docker-compose.static.yml`.

### 3.5 Teste și hook `pre-push` (nota 7)
- **Ce:** proiectul `Tests/` (xUnit): 8 unit (BookBody, CircuitBreaker, cheie cache, ParseInstances) + 5 integration (BookAPI rulat real, cu repository în memorie). Hook-ul `.githooks/pre-push` rulează `dotnet test`; dacă pică ceva, **push-ul nu pleacă**.
- **De ce:** cerința notei 7. Integration cu repository în memorie ca testele să nu depindă de MongoDB.
- **Activare după un clone nou:** `git config core.hooksPath .githooks`.

### 3.6 Alegerea cloud-ului (drumul, pe scurt)
| Încercare | Rezultat | Motiv |
|---|---|---|
| Azure for Students | eșuat | UTM nu e în lista de universități a Microsoft |
| GitHub Student Pack | respins | cerea 2FA și nume complet în billing |
| **AWS (Free plan)** | **ales** | 100 USD credit, 183 zile |
| AWS Lightsail Containers | abandonat | limita contului: doar 2 servicii de containere |
| **AWS EC2 (o mașină)** | **folosit** | fără limita aceea; rulează exact `docker compose` |

### 3.7 Deploy pe EC2
- **Ce:** scriptul `deploy/ec2.sh up` creează: security group (porturile deschise), cheie SSH, mașina `c7i-flex.large` (4 GB, Ubuntu 24.04, disc 30 GB). La prima pornire, `deploy/ec2-userdata.sh` instalează Docker, clonează repo-ul în `/opt/app` și pornește `docker compose`.
- **De ce o singură mașină:** cel mai simplu, ieftin și fără limitele serviciilor gestionate. Cerința „fiecare microserviciu cu adresa lui" e îndeplinită prin porturi separate.
- **Fișiere:** `deploy/ec2.sh`, `deploy/ec2-userdata.sh`, `docker-compose.cloud.yml` (repornire automată la reboot).

### 3.8 Consul în cloud
- **Ce:** mașina rulează Consul exact ca local; BookAPI se înregistrează singur, proxy-ul întreabă Consul ce instanțe sunt vii.
- **Securitate:** portul 8500 e deschis **doar pentru IP-ul tău**. Deschis pentru toți, oricine ar putea înregistra servicii false.

### 3.9 Teste pe cloud (nota 9)
- **Ce:** 5 teste în `Tests/Cloud/` care apelează aplicația din AWS: lista, health pe cele 3 instanțe, replicare PUT→toate instanțele→DELETE, cache MISS/HIT, XML.
- **De ce `[CloudFact]`:** testele se rulează doar dacă sunt setate adresele cloud. Altfel sunt sărite, deci `dotnet test` local și hook-ul rămân rapide și offline.

### 3.10 CI și CD
Vezi [secțiunea 5](#5-cum-funcționează-cicd).

---

## 4. Ghid de comenzi (cheat sheet)

> Rulează din folderul proiectului: `D:\Edward\Documents\Lectii\PAD\SmartProxy`.
> Scripturile `deploy/*.sh` sunt bash. Din **PowerShell** le rulezi cu lansatorul `.\deploy\run.cmd`, de exemplu `.\deploy\run.cmd ec2.sh status`. **Nu scrie `bash ./deploy/...` în PowerShell**: acolo `bash` pornește WSL (Linux), nu Git Bash, și scriptul dă erori. În **Git Bash** le rulezi direct: `./deploy/ec2.sh status`.

### 4.1 Înainte de orice: autentificare AWS
Sesiunea expiră după câteva ore. Dacă vezi erori de tip *credentials/expired*:
```powershell
& "C:\Program Files\Amazon\AWSCLIV2\aws.exe" login
```
Regiunea: `eu-north-1`. În browser apeși butonul de confirmare, iar PowerShell-ul rămâne blocat până termini.
Verificare: `& "C:\Program Files\Amazon\AWSCLIV2\aws.exe" sts get-caller-identity`

### 4.2 Mașina din AWS (cel mai important)
| Vrei să... | Comandă | Ce se întâmplă |
|---|---|---|
| vezi starea și adresele | `.\deploy\run.cmd ec2.sh status` | arată `running` + IP + adresele serviciilor, sau `stopped` |
| **pornești** mașina oprită | `.\deploy\run.cmd ec2.sh start` | pornește; **IP nou**; containerele pornesc singure în 1-2 min |
| **oprești** mașina (pauză) | `.\deploy\run.cmd ec2.sh stop` | oprește; **datele rămân**; plătești doar discul (câțiva cenți/zi) |
| ți s-a schimbat IP-ul tău | `.\deploy\run.cmd ec2.sh allow-my-ip` | redeschide SSH (22) și Consul UI (8500) pentru IP-ul curent |
| creezi totul de la zero | `.\deploy\run.cmd ec2.sh up` | mașină nouă, aplicația se construiește singură (~10 min) |
| **ștergi totul** | `.\deploy\run.cmd ec2.sh down` | șterge mașina, security group, cheia. **Pierzi datele** (cărțile) |

**Regula:** când nu lucrezi la proiect câteva zile, rulează `stop`. Când ai terminat laboratorul (după notare), rulează `down`.

### 4.3 Testare
| Vrei să... | Comandă |
|---|---|
| rulezi testele locale (unit + integration) | `dotnet test Tests/Tests.csproj` |
| rulezi testele pe **cloud** (mașina trebuie să ruleze) | `.\deploy\run.cmd test-cloud.sh` |
| demonstrezi reziliența pe cloud (oprește o instanță, scrie, repornește) | `.\deploy\run.cmd resilience-test.sh` |

### 4.4 Aplicația locală (fără cloud)
```powershell
# prima dată (construiește imaginile, secvențial)
$env:COMPOSE_PARALLEL_LIMIT = 1
docker compose build
docker compose up -d

docker compose ps          # starea containerelor
docker compose logs -f proxy   # loguri live (Ctrl+C iese)
docker compose down        # oprește totul (datele din volume rămân)

# populează 30 de cărți prin proxy
powershell -ExecutionPolicy Bypass -File Populate-Books.ps1
```
Adrese locale: proxy http://localhost:9000/api/book · BookAPI http://localhost:5032 / 5033 / 5034 · Consul http://localhost:8500
Cere ca **Docker Desktop** să fie pornit.

Mod fără Consul (listă statică, ca în cloud la început):
```powershell
docker compose -f docker-compose.yml -f docker-compose.override.yml -f docker-compose.static.yml up -d
```

### 4.5 Populare și test manual în cloud
```powershell
# după `start`, ia IP-ul din `status`, apoi:
powershell -ExecutionPolicy Bypass -File Populate-Books.ps1 -ProxyUrl "http://<IP>:9000/api/book"
curl -i http://<IP>:9000/api/book       # vezi X-Cache și X-Served-By în header
```
În Postman: **PUT** `http://<IP>:9000/api/book`, Body → raw → JSON, cu `title`, `author`, `publishedYear`, `pages`, `genre`. `id` gol sau lipsă = carte nouă. **DELETE** `http://<IP>:9000/api/book/{id}` → `204`.

### 4.6 Intrare pe mașină (SSH) și loguri
```powershell
ssh -i $HOME\.ssh\pad-lab4.pem ubuntu@<IP>
```
Apoi pe mașină:
```bash
sudo docker ps                              # containerele care rulează
sudo docker images                          # imaginile (proxy, bookapi, mongo, redis, consul)
sudo docker logs app-proxy-1 --tail 50      # loguri proxy (la fel: app-bookapi1-1, app-consul-1, ...)
sudo docker stop app-bookapi2-1             # simulează căderea unei instanțe
sudo docker start app-bookapi2-1            # o repornește
sudo tail -f /var/log/pad-deploy.log        # logul CD-ului (deploy automat)
sudo tail /var/log/pad-setup.log            # logul instalării inițiale
exit
```
SSH merge doar de pe IP-ul tău (vezi `allow-my-ip` dacă nu se mai conectează).

### 4.7 Git și hook
```powershell
git config core.hooksPath .githooks   # o singură dată după un clone nou (activează hook-ul)
git push origin HEAD:main             # hook-ul rulează testele; dacă pică, push-ul se oprește
```
Branch-ul local se numește `master`, pe GitHub e `main`, de aceea `HEAD:main`.

---

## 5. Cum funcționează CI/CD

```
 tu: git push
        │
        ▼
 [1] hook local pre-push ──(teste pică)──► push BLOCAT
        │ (teste trec)
        ▼
 [2] GitHub Actions CI (.github/workflows/ci.yml) rulează testele pe o mașină curată
        │ (verde)
        ▼
 [3] mașina EC2 (cron la 2 min, deploy/auto-deploy.sh) vede commit nou + CI verde
        │
        ▼
     git reset --hard + docker compose build + up -d  → aplicația se actualizează singură
```

- **CI** (Continuous Integration) = testele rulează automat la fiecare push. Rezultatul îl vezi pe GitHub, tab-ul **Actions**.
- **CD** (Continuous Deployment) = dacă CI e verde, aplicația din cloud se actualizează singură, în ~2-4 minute.
- **De ce „pull" și nu „push" prin SSH:** GitHub ar fi avut nevoie fie de acces SSH (port 22 deschis pentru toți), fie de chei AWS secrete. Aici mașina *întreabă* GitHub, deci nu există secrete și nu se deschide niciun port nou.
- Dacă CI **pică**, mașina scrie în `/var/log/pad-deploy.log` „NU fac deploy" și rămâne pe versiunea veche.
- Când mașina e oprită, CD nu rulează. La pornire face deploy-ul dacă între timp a apărut un commit nou cu CI verde.

---

## 6. Costuri și securitate

### Costuri
- Contul e pe **Free plan**: 100 USD credit, 183 zile. Când creditul se termină sau expiră perioada, serviciile se **opresc**, nu se taxează automat.
- Mașina pornită: aproximativ **2 USD pe zi** din credit. Oprită: doar discul (câțiva cenți/zi).
- **Nu apăsa niciodată „Upgrade plan"** în consola AWS. Doar așa ai putea fi taxat.
- Ca să vezi creditul rămas: consola AWS → pagina principală, cardul *Cost and usage*.

### Securitate (ce e deschis)
| Port | Cine are acces | De ce |
|---|---|---|
| 22 (SSH) | doar IP-ul tău | administrare |
| 8500 (Consul) | doar IP-ul tău | altfel oricine ar putea înregistra servicii false |
| 9000, 5032-5034 | public | proxy-ul și instanțele, ca să poată fi demonstrate |

- Cheia SSH e în `C:\Users\Edward\.ssh\pad-lab4.pem` (în afara repo-ului). **Nu o pune în Git și nu o trimite nimănui.**
- În repo nu există parole sau chei AWS.
- MongoDB și Redis nu sunt expuse în afara mașinii (porturile lor nu sunt în security group).

### Unde vezi proiectul în consola AWS
https://eu-north-1.console.aws.amazon.com/ec2/home?region=eu-north-1#Instances → instanța `pad-lab4`. **Verifică regiunea (Stockholm)** în dreapta sus. Imaginile și containerele Docker nu apar în consolă, ci doar pe mașină (`sudo docker images`, `sudo docker ps`).

---

## 7. Probleme frecvente

| Simptom | Cauză probabilă | Soluție |
|---|---|---|
| `invalid option name ... pipefail` sau scriptul nu pornește | în PowerShell, `bash` este WSL, nu Git Bash | folosește `.\deploy\run.cmd ec2.sh <comandă>` sau Git Bash |
| `ec2.sh` dă eroare de tip *credentials*/*expired* | sesiunea AWS a expirat | `aws login` (4.1) |
| `ec2.sh status` zice `stopped` | mașina e oprită | `.\deploy\run.cmd ec2.sh start` |
| adresele din documentație nu mai merg | IP-ul s-a schimbat după `stop`/`start` | `.\deploy\run.cmd ec2.sh status` arată IP-ul nou |
| SSH sau Consul UI nu se mai deschid | ți s-a schimbat IP-ul tău | `.\deploy\run.cmd ec2.sh allow-my-ip` |
| proxy-ul nu răspunde imediat după `start` | containerele încă pornesc | așteaptă 1-2 minute |
| `docker compose up --build` dă `image already exists` | build paralel cu același tag | `$env:COMPOSE_PARALLEL_LIMIT=1`, apoi `docker compose build` |
| `Populate-Books.ps1` dă „running scripts is disabled" | execution policy PowerShell | `powershell -ExecutionPolicy Bypass -File Populate-Books.ps1` |
| `git push` e blocat | testele pică | rulează `dotnet test Tests/Tests.csproj` și repară; mesajul din hook spune care |
| `dotnet test` nu merge | lipsește SDK 10 | `winget install Microsoft.DotNet.SDK.10` |
| după `down`/`up`, lista de cărți e goală | baza e nouă | rulează `Populate-Books.ps1` cu IP-ul nou |
| CD nu actualizează aplicația | CI roșu sau încă în curs | verifică tab-ul Actions și `sudo tail /var/log/pad-deploy.log` pe mașină |
| Docker nu pornește local | Docker Desktop oprit | pornește Docker Desktop |

---

## 8. Ce a rămas de făcut
- **Nota 10:** server **MCP** local, cu tool-uri (`get_all_books`, `get_book_by_id`, `create_book`, `update_book`, `delete_book`), fiecare cu descriere și parametri, conectat la un agent care apelează API-ul din cloud („dă-mi toate cărțile").
- **Nota 5-6** (dacă o cere profesorul separat): frontend simplu pe GitHub Pages, care citește cărțile de la proxy. Cere activarea CORS pe proxy.
- La final, pentru prezentare: arată consola EC2 cu mașina, cele 4 adrese în browser, Consul UI cu cele 3 instanțe, tab-ul Actions cu CI verde și `.\deploy\run.cmd resilience-test.sh`.
- După notare: `.\deploy\run.cmd ec2.sh down` ca să nu mai consume credit.

---

## 9. Glosar
- **Microserviciu:** o aplicație mică, de sine stătătoare. Aici: proxy-ul și fiecare BookAPI.
- **Gateway / proxy:** punctul unic de intrare; decide către ce instanță merge fiecare cerere.
- **Circuit breaker:** dacă o instanță dă erori de mai multe ori la rând, e ocolită temporar.
- **Service discovery (Consul):** un registru în care serviciile se înregistrează și sunt verificate (health check).
- **Cache (Redis):** memorie rapidă în care se păstrează răspunsurile la GET (`X-Cache: HIT/MISS`).
- **Replay:** scrierile ratate pentru o instanță căzută se rețin într-o coadă și se aplică după ce revine.
- **Container / imagine Docker:** imaginea e „rețeta" împachetată, containerul e instanța care rulează.
- **EC2:** serviciul AWS de mașini virtuale.
- **Security group:** firewall-ul mașinii; spune ce porturi sunt deschise și pentru cine.
- **CI / CD:** testare automată / instalare automată după fiecare modificare.
- **MCP (Model Context Protocol):** un standard prin care un agent AI se conectează la „tool-uri" (funcții cu descriere și parametri).
