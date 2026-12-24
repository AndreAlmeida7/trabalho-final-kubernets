# Resultado dos testes

Gerado por `scripts/testar.sh` em 24/12/2026 17:13 -0300. Passaram **11 de 12**.

```text
NAME                          STATUS   ROLES           AGE   VERSION        ZONE
k3d-trabalho-final-agent-0    Ready    <none>          16m   v1.37.4+k3s1   zona-b
k3d-trabalho-final-agent-1    Ready    <none>          16m   v1.37.4+k3s1   zona-c
k3d-trabalho-final-server-0   Ready    control-plane   17m   v1.37.4+k3s1   zona-a

NAME                              READY   STATUS    RESTARTS      AGE     IP           NODE                          NOM
guess-backend-7c48bb699f-56zkx    1/1     Running   1 (6s ago)    7m2s    10.42.3.10   k3d-trabalho-final-agent-1    <no
guess-backend-7c48bb699f-89jnm    1/1     Running   1 (12s ago)   6m52s   10.42.2.10   k3d-trabalho-final-agent-0    <no
guess-backend-7c48bb699f-h5pgc    1/1     Running   1 (16s ago)   5m56s   10.42.3.13   k3d-trabalho-final-agent-1    <no
guess-db-0                        1/1     Running   0             59s     10.42.2.13   k3d-trabalho-final-agent-0    <no
guess-frontend-586cb6456b-68mjc   1/1     Running   0             6m59s   10.42.0.12   k3d-trabalho-final-server-0   <no
guess-frontend-586cb6456b-jqscq   1/1     Running   0             7m2s    10.42.3.11   k3d-trabalho-final-agent-1    <no
guess-frontend-586cb6456b-qnt5r   1/1     Running   0             7m      10.42.2.9    k3d-trabalho-final-agent-0    <no

NAME                                        MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
poddisruptionbudget.policy/guess-backend    N/A             1                 1                     14m
poddisruptionbudget.policy/guess-frontend   N/A             1                 1                     14m

NAME                                                REFERENCE                  TARGETS        MINPODS   MAXPODS   REPLICAS   AGE
horizontalpodautoscaler.autoscaling/guess-backend   Deployment/guess-backend   cpu: 20%/50%   3         6         3          14m

docker.io/andreralmeida/guess-backend:1.0.0 docker.io/andreralmeida/guess-backend@sha256:ec3cc1b5911e35615cac2c6bb3d5282e6ba1ee8ab00d59a6429366914911e3c5
docker.io/andreralmeida/guess-frontend:1.0.0 docker.io/andreralmeida/guess-frontend@sha256:8fb978bd3e0a4cfe342391e9dd4e6660cf0913752f87eb47407d770295022f14
docker.io/library/postgres:16-alpine docker.io/library/postgres@sha256:e7642ac3e515e24afb33f63eb6a21f3326e4c0ae6110129f5ef206ee48502c93
```

## Resumo

| Teste | Recomendação | Resultado |
|---|---|---|
| Aplicação responde por HTTPS pelo Gateway | 0.1.4 | PASSOU |
| Réplicas distribuídas nas três zonas | 0.3.1 e 1.3.2 | PASSOU |
| NetworkPolicy isola o banco | 1.1.3 e 2.1.2 | PASSOU |
| Pod Security bloqueia pod privilegiado | 1.4.1 | PASSOU |
| Contêiner sem root, sem token e com disco somente leitura | 1.4.1 e 1.4.2 | PASSOU |
| Backend usa usuário restrito no banco | 0.4.2 | PASSOU |
| Nenhuma senha versionada no repositório | 1.4.3 | PASSOU |
| Volume do banco é preservado (Retain) | 1.2.1 | PASSOU |
| Esvaziar um nó não interrompe o serviço | 1.3.3 e 5.7 | PASSOU |
| HPA escala sob carga e volta ao mínimo | 2.3.2 | FALHOU |
| Dados sobrevivem à recriação do pod do banco | 1.2.1 | PASSOU |
| Backup restaurado e conferido | 2.2.1 | PASSOU |

## Detalhes

### Aplicação responde por HTTPS pelo Gateway

Recomendação 0.1.4. Resultado: **PASSOU**

```text
criou o jogo: ymbI1wHr
palpite certo: {"result":"Correct"}
listener: https rotas=1
tipo do Service do frontend: ClusterIP
```

### Réplicas distribuídas nas três zonas

Recomendação 0.3.1 e 1.3.2. Resultado: **PASSOU**

```text
      1 backend zona-a
      1 backend zona-b
      1 backend zona-c
      1 frontend zona-a
      1 frontend zona-b
      1 frontend zona-c
```

### NetworkPolicy isola o banco

Recomendação 1.1.3 e 2.1.2. Resultado: **PASSOU**

```text
sem política, outro namespace -> banco: 10.42.2.6:5432 - accepting connections
com política, outro namespace -> banco: 10.42.2.6:5432 - no response
com política, frontend -> banco:        10.42.2.6:5432 - no response
com política, backend -> banco:         10.42.2.6:5432 - accepting connections
```

### Pod Security bloqueia pod privilegiado

Recomendação 1.4.1. Resultado: **PASSOU**

```text
Error from server (Forbidden): pods "invasor" is forbidden: violates PodSecurity "restricted:latest": privileged (container "invasor" must not set securityContext.privileged=true), allowPrivilegeEscalation != false (container "invasor" must set securityContext.allowPrivilegeEscalation=false), unrestricted capabilities (container "invasor" must set securityContext.capabilities.drop=["ALL"]), runAsNonRoot != true (pod or container "invasor" must set securityContext.runAsNonRoot=true), seccompProfile (pod or container "invasor" must set securityContext.seccompProfile.type to "RuntimeDefault" or "Localhost")
```

### Contêiner sem root, sem token e com disco somente leitura

Recomendação 1.4.1 e 1.4.2. Resultado: **PASSOU**

```text
uid=10001 gid=10001 groups=10001
ls: cannot access '/var/run/secrets/kubernetes.io': No such file or directory
touch: cannot touch '/app/x': Read-only file system
```

### Backend usa usuário restrito no banco

Recomendação 0.4.2. Resultado: **PASSOU**

```text
guess_app superusuario=false
3 conexoes de guess_app
DELETE como guess_app: ERROR:  permission denied for table game
SET
command terminated with exit code 1
```

### Nenhuma senha versionada no repositório

Recomendação 1.4.3. Resultado: **PASSOU**

```text
ocorrências nos manifestos: nenhuma
segredos criados fora do Git: secret/guess-db-admin secret/guess-db-app 
```

### Volume do banco é preservado (Retain)

Recomendação 1.2.1. Resultado: **PASSOU**

```text
PVC               CLASSE         POLITICA   STATUS
data-guess-db-0   banco-retain   Retain     Bound
```

### Esvaziar um nó não interrompe o serviço

Recomendação 1.3.3 e 5.7. Resultado: **PASSOU**

```text
nó esvaziado: k3d-trabalho-final-agent-1
pods que estavam nele: guess-backend-6c95999d47-5nng2 guess-frontend-644d6c486b-xgg4l
requisições durante o drain: 117, com erro: 0
pod/guess-frontend-644d6c486b-xgg4l evicted
pod/guess-backend-6c95999d47-5nng2 evicted
node/k3d-trabalho-final-agent-1 drained
```

### HPA escala sob carga e volta ao mínimo

Recomendação 2.3.2. Resultado: **FALHOU**

```text
antes:  guess-backend   Deployment/guess-backend   cpu: <unknown>/50%   3     6     3     8m35s
pico de CPU registrado: guess-backend   Deployment/guess-backend   cpu: 303%/50%   3     6     3     9m1s
máximo de réplicas pedido pelo HPA: 6, depois da carga: 6
```

### Dados sobrevivem à recriação do pod do banco

Recomendação 1.2.1. Resultado: **PASSOU**

```text
jogo EdNhCtHy criado antes da remoção do pod; palpite depois: <html>
<head><title>502 Bad Gateway</title></head>
<body>
<center><h1>502 Bad Gateway</h1></center>
<hr><center>nginx/1.28.3</center>
</body>
</html>
tempo até todas as réplicas responderem: 57s
transações deixadas abertas pelo backend: 1
reinícios do backend: 1 1 1 (a liveness restabelece a conexão, ver limitações)
```

### Backup restaurado e conferido

Recomendação 2.2.1. Resultado: **PASSOU**

```text
linhas antes: 4 | após apagar: 0 | após restaurar: 4
palpite em jogo restaurado: {"result":"Correct"}
duração: 3s
```
