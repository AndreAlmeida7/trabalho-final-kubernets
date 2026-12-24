#!/usr/bin/env bash
# Executa os testes e grava evidencias/resultado.md. Uso: bash scripts/testar.sh
set -uo pipefail
cd "$(dirname "$0")/.."
NS=guess-game; HOST=guess.localtest.me; URL="https://$HOST:8443"
OUT=evidencias/resultado.md; OK=0; NOK=0; CORPO=$(mktemp); RESUMO=$(mktemp)
k() { kubectl --context k3d-trabalho-final "$@"; }
req() { curl -sk --noproxy '*' --max-time 10 --resolve "$HOST:8443:127.0.0.1" "$@"; }
# registra: nome | recomendação | 0 = passou | evidência
reg() {
  local r; if [ "$3" = 0 ]; then r=PASSOU; OK=$((OK+1)); else r=FALHOU; NOK=$((NOK+1)); fi
  printf '[%s] %s\n' "$r" "$1"
  printf '| %s | %s | %s |\n' "$1" "$2" "$r" >>"$RESUMO"
  printf '\n### %s\n\nRecomendação %s. Resultado: **%s**\n\n```text\n%s\n```\n' "$1" "$2" "$r" "$4" >>"$CORPO"
}
pronto() { k -n $NS rollout status "$1" --timeout=180s >/dev/null; }
json() { sed -n "s/.*\"$1\": *\"\([^\"]*\)\".*/\1/p"; }
novo_jogo() { req -H 'Content-Type: application/json' -d "{\"password\":\"$1\"}" "$URL/api/create" | json game_id; }
palpite() { req -H 'Content-Type: application/json' -d "{\"guess\":\"$2\"}" "$URL/api/guess/$1"; }
sql() { k -n $NS exec -i guess-db-0 -c postgres -- psql -U postgres -d guess -At "$@"; }

# pod temporário que tenta abrir a porta do banco: sonda NAMESPACE NOME COMPONENTE
sonda() {
  k -n "$1" delete pod "$2" --ignore-not-found --wait >/dev/null 2>&1
  k -n "$1" apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: $2, labels: {app.kubernetes.io/component: $3}}
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext: {runAsNonRoot: true, runAsUser: 70, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: c
      image: postgres:16-alpine
      command: [sh, -c, "sleep 5; pg_isready -t 5 -h $DBIP -p 5432 -U postgres"]
      securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
Y
  for _ in $(seq 1 40); do case $(k -n "$1" get pod "$2" -o jsonpath='{.status.phase}') in Succeeded|Failed) break;; esac; sleep 1; done
  k -n "$1" logs "$2" 2>&1; k -n "$1" delete pod "$2" --wait=false >/dev/null
}

echo "Executando os testes (de 5 a 15 minutos)..."
pronto deploy/guess-backend; pronto deploy/guess-frontend; pronto sts/guess-db
DBIP=$(k -n $NS get pod guess-db-0 -o jsonpath='{.status.podIP}')

# 1 ------------------------------------------------------------------
ID=$(novo_jogo segredo); R=$(palpite "$ID" segredo)
[[ $R == *Correct* ]]; reg "Aplicação responde por HTTPS pelo Gateway" "0.1.4" $? "criou o jogo: ${ID:-nenhum}
palpite certo: $R
listener: $(k -n plataforma get gateway publico -o jsonpath='{.status.listeners[0].name} rotas={.status.listeners[0].attachedRoutes}')
tipo do Service do frontend: $(k -n $NS get svc guess-frontend -o jsonpath='{.spec.type}')"

# 2 ------------------------------------------------------------------
ZONAS=$(for c in backend frontend; do k -n $NS get pods -l app.kubernetes.io/component=$c --field-selector=status.phase=Running -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | while read -r n; do echo "$c $(k get node "$n" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}')"; done | sort | uniq -c; done)
[ "$(echo "$ZONAS" | grep -c zona-)" = 6 ]; reg "Réplicas distribuídas nas três zonas" "0.3.1 e 1.3.2" $? "$ZONAS"

# 3 ------------------------------------------------------------------
k create namespace intruso >/dev/null 2>&1
k delete -f aplicacao/networkpolicy.yaml >/dev/null; sleep 5
ANTES=$(sonda intruso sonda qualquer)
k apply -f aplicacao/networkpolicy.yaml >/dev/null; sleep 8
DEPOIS=$(sonda intruso sonda qualquer); FRONT=$(sonda $NS sonda-front frontend); BACK=$(sonda $NS sonda-back backend)
[[ $ANTES == *accepting* && $DEPOIS == *"no response"* && $FRONT == *"no response"* && $BACK == *accepting* ]]
reg "NetworkPolicy isola o banco" "1.1.3 e 2.1.2" $? "sem política, outro namespace -> banco: $ANTES
com política, outro namespace -> banco: $DEPOIS
com política, frontend -> banco:        $FRONT
com política, backend -> banco:         $BACK"
k delete namespace intruso --wait=false >/dev/null

# 4 ------------------------------------------------------------------
R=$(k -n $NS run invasor --image=postgres:16-alpine --privileged 2>&1); [[ $R == *"violates PodSecurity"* ]]
reg "Pod Security bloqueia pod privilegiado" "1.4.1" $? "$R"

# 5 ------------------------------------------------------------------
R=$(k -n $NS exec deploy/guess-backend -c backend -- sh -c 'id; ls /var/run/secrets/kubernetes.io 2>&1; touch /app/x 2>&1')
[[ $R == *uid=10001* && $R == *"No such file"* && $R == *"Read-only"* ]]
reg "Contêiner sem root, sem token e com disco somente leitura" "1.4.1 e 1.4.2" $? "$R"

# 6 ------------------------------------------------------------------
P=$(sql -c "select rolname||' superusuario='||rolsuper from pg_roles where rolname='guess_app'")
D=$(sql -c "set role guess_app; delete from game" 2>&1); S=$(sql -c "select count(*)||' conexoes de guess_app' from pg_stat_activity where usename='guess_app'")
[[ $P == *superusuario=false* && $D == *"permission denied"* && $S != 0* ]]
reg "Backend usa usuário restrito no banco" "0.4.2" $? "$P
$S
DELETE como guess_app: $D"

# 7 ------------------------------------------------------------------
G=$(grep -rnE '(password|senha): *[^ {$]' aplicacao plataforma | grep -v secretKeyRef)
V=$(k get secret -n $NS -o name | tr '\n' ' ')
[ -z "$G" ]; reg "Nenhuma senha versionada no repositório" "1.4.3" $? "ocorrências nos manifestos: ${G:-nenhuma}
segredos criados fora do Git: $V"

# 8 ------------------------------------------------------------------
R=$(k get pv -o custom-columns='PVC:.spec.claimRef.name,CLASSE:.spec.storageClassName,POLITICA:.spec.persistentVolumeReclaimPolicy,STATUS:.status.phase')
[[ $R == *Retain* ]]; reg "Volume do banco é preservado (Retain)" "1.2.1" $? "$R"

# 9 ------------------------------------------------------------------
BDNO=$(k -n $NS get pod guess-db-0 -o jsonpath='{.spec.nodeName}')
NO=$(k get nodes -o name | grep agent | sed 's|node/||' | grep -vx "$BDNO" | head -1)
LOG=$(mktemp); FIM=$(mktemp)
ANTESD=$(k -n $NS get pods -o wide --no-headers | awk -v n="$NO" '$7==n{print $1}')
( while [ ! -e "$FIM.pare" ]; do req -o /dev/null -w '%{http_code}\n' -H 'Content-Type: application/json' -d '{"guess":"x"}' "$URL/api/guess/$ID" >>"$LOG"; sleep 0.1; done ) & L=$!
sleep 3; DR=$(k drain "$NO" --ignore-daemonsets --delete-emptydir-data --timeout=180s 2>&1); RC=$?
pronto deploy/guess-backend; pronto deploy/guess-frontend; sleep 5; touch "$FIM.pare"; wait $L; k uncordon "$NO" >/dev/null
# o Kubernetes não redistribui pods quando o nó volta; um novo rollout reequilibra as zonas
k -n $NS rollout restart deploy/guess-backend deploy/guess-frontend >/dev/null; pronto deploy/guess-backend; pronto deploy/guess-frontend; sleep 15
T=$(wc -l <"$LOG"); E=$(grep -vc '^200$' "$LOG")
[ $RC = 0 ] && [ "$E" = 0 ] && [ "$T" -gt 20 ]; reg "Esvaziar um nó não interrompe o serviço" "1.3.3 e 5.7" $? "nó esvaziado: $NO
pods que estavam nele: $(echo $ANTESD)
requisições durante o drain: $T, com erro: $E
$(echo "$DR" | grep -E 'evicted|drained')"

# 10 -----------------------------------------------------------------
INI=$(k -n $NS get hpa guess-backend --no-headers)
k -n $NS apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: carga, labels: {app.kubernetes.io/component: frontend}}
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext: {runAsNonRoot: true, runAsUser: 10001, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: c
      image: andreralmeida/guess-backend:1.0.0
      command:
        - python
        - -c
        - |
          import threading, urllib.request
          def f():
              while True:
                  try: urllib.request.urlopen("http://guess-backend:5000/health", timeout=5).read()
                  except Exception: pass
          [threading.Thread(target=f).start() for _ in range(8)]
      securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
Y
MAX=3; for _ in $(seq 1 36); do sleep 5; N=$(k -n $NS get hpa guess-backend -o jsonpath='{.status.desiredReplicas}'); [ "${N:-0}" -gt $MAX ] && MAX=$N && PICO=$(k -n $NS get hpa guess-backend --no-headers); [ $MAX -ge 5 ] && break; done
k -n $NS delete pod carga --grace-period=0 --force >/dev/null 2>&1
# até 10 minutos para reduzir
for _ in $(seq 1 120); do sleep 5; N=$(k -n $NS get hpa guess-backend -o jsonpath='{.status.desiredReplicas}'); [ "$N" = 3 ] && break; done
[ $MAX -gt 3 ] && [ "$N" = 3 ]; reg "HPA escala sob carga e volta ao mínimo" "2.3.2" $? "antes:  $INI
pico de CPU registrado: ${PICO:-sem escala}
máximo de réplicas pedido pelo HPA: $MAX, depois da carga: $N"

# 11 -----------------------------------------------------------------
ID=$(novo_jogo persiste); S0=$(date +%s); k -n $NS delete pod guess-db-0 >/dev/null; pronto sts/guess-db
R=""; for _ in $(seq 1 60); do R=$(palpite "$ID" persiste); C=0; for _ in 1 2 3 4 5 6 7 8 9; do [[ $(palpite "$ID" persiste) == *Correct* ]] && C=$((C+1)); done; [ $C = 9 ] && break; sleep 3; done
S1=$(( $(date +%s)-S0 )); [ "${C:-0}" = 9 ]; reg "Dados sobrevivem à recriação do pod do banco" "1.2.1" $? "jogo $ID criado antes da remoção do pod; palpite depois: $R
tempo até todas as réplicas responderem: ${S1}s
transações deixadas abertas pelo backend: $(sql -c "select count(*) from pg_stat_activity where usename='guess_app' and state='idle in transaction'")
reinícios do backend: $(k -n $NS get pods -l app.kubernetes.io/component=backend -o jsonpath='{range .items[*]}{.status.containerStatuses[0].restartCount} {end}')(a liveness restabelece a conexão, ver limitações)"

# 12 -----------------------------------------------------------------
ID=$(novo_jogo restaura); DUMP=$(mktemp); S0=$(date +%s)
# DELETE e não TRUNCATE: o backend deixa transações abertas e o TRUNCATE esperaria por elas
k -n $NS exec guess-db-0 -c postgres -- pg_dump --lock-wait-timeout=20s -U postgres -d guess -t game --data-only >"$DUMP"
A=$(sql -c "select count(*) from game"); sql -c "delete from game" >/dev/null; Z=$(sql -c "select count(*) from game")
sql -q <"$DUMP" >/dev/null; B=$(sql -c "select count(*) from game"); R=$(palpite "$ID" restaura); S1=$(( $(date +%s)-S0 ))
[ "$A" = "$B" ] && [ "$Z" = 0 ] && [[ $R == *Correct* ]]; reg "Backup restaurado e conferido" "2.2.1" $? "linhas antes: $A | após apagar: $Z | após restaurar: $B
palpite em jogo restaurado: $R
duração: ${S1}s"
rm -f "$DUMP" "$LOG" "$FIM" "$FIM.pare"

{ echo "# Resultado dos testes"; echo
  echo "Gerado por \`scripts/testar.sh\` em $(date '+%d/%m/%Y %H:%M %z'). Passaram **$OK de $((OK+NOK))**."; echo
  echo '```text'; k get nodes -L topology.kubernetes.io/zone; echo; k -n $NS get pods -o wide | cut -c1-120; echo; k -n $NS get pdb,hpa; echo; k -n $NS get pods -o jsonpath='{range .items[*].status.containerStatuses[*]}{.image}{" "}{.imageID}{"\n"}{end}' | sort -u; echo '```'; echo
  [ -n "${NOTA_AMBIENTE:-}" ] && printf '> %s\n\n' "$NOTA_AMBIENTE"
  echo "## Resumo"; echo; echo "| Teste | Recomendação | Resultado |"; echo "|---|---|---|"; cat "$RESUMO"; echo; echo "## Detalhes"; cat "$CORPO"; } >"$OUT"
rm -f "$CORPO" "$RESUMO"; echo; echo "$OK passaram, $NOK falharam. Evidências em $OUT"; [ $NOK = 0 ]
