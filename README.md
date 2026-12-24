# Trabalho final de Kubernetes: laboratório de validação

- **Nome:** André Almeida
- **Matrícula:** 263225
- **CP:** 1216219

Este repositório comprova, em um cluster k3d, parte da proposta de boas práticas para os Dias 0, 1 e 2 ([documento em PDF](docs/Trabalho_Final_Kubernetes_Andre_Almeida.pdf)). A aplicação é o Guess Game do [trabalho anterior](https://github.com/AndreAlmeida7/estrutura_Kubernets), com as mesmas imagens e o código inalterado. O que mudou foram os manifestos.

Os códigos entre parênteses, como 1.1.3, são os das recomendações do documento.

## Como rodar

Pré-requisitos: Docker, `k3d` 5.8 ou mais novo, `kubectl`, `openssl` e `curl`, com cerca de 4 GB de memória livre e a porta 8443 desocupada. Os scripts são em Bash: rode na VM Linux do curso, no WSL ou no Git Bash.

```bash
git clone https://github.com/AndreAlmeida7/trabalho-final-kubernets.git
cd trabalho-final-kubernets
bash scripts/criar.sh      # cluster, plataforma e aplicação
bash scripts/testar.sh     # 12 testes, 5 a 15 minutos; grava evidencias/resultado.md
bash scripts/remover.sh    # apaga o cluster
```

O jogo fica em **https://guess.localtest.me:8443**. O nome resolve para `127.0.0.1` e o certificado é autoassinado, então o navegador mostra um aviso.

## O que foi corrigido

| Antes | Agora | Recomendação |
|---|---|---|
| Senha do banco no Git | Gerada na criação e guardada só no cluster | 1.4.3 |
| Backend como superusuário do PostgreSQL | Usuário `guess_app`, que só lê e insere em `game` | 0.4.2 |
| Sem NetworkPolicy | Negação por padrão e três fluxos liberados | 1.1.3 |
| NodePort 30080 sem TLS | Gateway API com HTTPS | 0.1.4 |
| Contêineres sem `securityContext` | Pod Security `restricted`, sem root e sem token | 1.4.1, 1.4.2 |
| Réplicas em qualquer nó | Uma por zona, com PDB | 1.3.2, 1.3.3 |
| Volume apagado junto com o PVC | StorageClass com `Retain` | 1.2.1 |
| Sem limite por namespace | ResourceQuota e LimitRange | 1.6.2 |

## Arquitetura

```
navegador ─► :8443 ─► Gateway "publico" (namespace plataforma, TLS)
                          │ HTTPRoute
                          ▼
        ┌──────────── namespace guess-game ────────────┐
        │ frontend (NGINX) ─► backend (Flask) ─► banco │
        │   3 réplicas         3 a 6, HPA     1 réplica│
        └──────────────────────────────────────────────┘
        zona-a (server) │ zona-b (agent) │ zona-c (agent)
```

- `cluster/`: configuração do k3d, com três nós rotulados como zonas
- `plataforma/`: Gateway, StorageClass e ajuste do Traefik (papel da equipe de plataforma)
- `aplicacao/`: manifestos do jogo, aplicados com Kustomize
- `scripts/`: criação, testes e remoção
- `evidencias/`: saída da última execução dos testes

## Resultado

Na execução registrada em [evidencias/resultado.md](evidencias/resultado.md), **11 de 12 testes passaram**. O arquivo é sobrescrito a cada execução de `testar.sh`.

O teste que falhou foi o do HPA: ele subiu de 3 para 6 réplicas, mas a volta a 3 passou dos quatro minutos que o script esperava. O retrato no início do arquivo, tirado no fim da bateria, já mostra 3 réplicas. Depois dessa execução, o limite do script foi ampliado para dez minutos.

O que só apareceu ao rodar de verdade:

1. **`pg_isready` sem `-U` falha com UID sem nome.** Ao tirar o root do contêiner, o initContainer ficou preso. A validação por esquema não pega esse erro.
2. **O Kubernetes não redistribui pods sozinho.** Depois que um nó esvaziado volta, as réplicas continuam concentradas até o próximo rollout. O mesmo acontece quando o HPA reduz réplicas.
3. **O backend deixa transações abertas.** `retrieve()` faz `SELECT` sem `commit`. Um `TRUNCATE` ou `ALTER TABLE` ficaria esperando por elas e travaria as leituras seguintes.
4. **A queda do banco custa cerca de um minuto ao backend.** O código não reconecta, e o serviço só volta quando a liveness reinicia os contêineres.

Os itens 3 e 4 pedem correção no código do jogo, que ficou fora do escopo.

## Limites

O laboratório não testa tudo o que o documento propõe:

- **Control plane** com um nó só; não há teste de quórum do etcd.
- **Banco** com uma instância. CloudNativePG, arquivamento de WAL e cofre externo de segredos não foram instalados.
- **Gateway** pelo Traefik, que já vem no k3s, no lugar do Envoy Gateway. O HTTPRoute é padrão e serve aos dois.
- **Zonas** simuladas por rótulo na mesma máquina.
- **Imagens** por tag. Os digests em uso aparecem na evidência e podem ser fixados a partir dela (1.5.4).
