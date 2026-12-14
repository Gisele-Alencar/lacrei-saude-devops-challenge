<h1 align="center">Desafio DevOps & SecOps — Lacrei Saúde</h1>

<p align="center">
  <img src="https://skillicons.dev/icons?i=python,django,docker,terraform,aws,githubactions,linux" alt="Tecnologias utilizadas" />
</p>

---

## Sobre o Projeto

Projeto de infraestrutura, automação e segurança desenvolvido em **Python** e **Django 5** com foco na proteção de dados sensíveis na área da saúde (**LGPD**) e monitoramento contínuo.

A aplicação disponibiliza um endpoint de verificação de saúde (`/health/`) executado em container **Docker** sem privilégios de administrador (`root`), validado por uma esteira automatizada no **GitHub Actions** e preparado para implantação na **AWS** via **Terraform** e o projeto foi desenvolvido e testado em ambiente **Linux (Parrot OS)**, reunindo análise estática de código, prevenção contra vazamento de credenciais, cofre de segredos e alertas automáticos de indisponibilidade.

## Arquitetura do Projeto e e Fluxo de CI/CD

```mermaid
flowchart LR
    Dev[Desenvolvedora] -->|Push / PR| GH[GitHub]
    GH -->|Dispara| CI[GitHub Actions CI/SecOps]

    subgraph Esteira [Qualidade e Segurança]
        CI --> Lint[Ruff + Pytest]
        CI --> Sec[Gitleaks + pip-audit]
        CI --> Doc[Docker Build]
        CI --> TF[Terraform Validate]
    end

    subgraph Nuvem [Arquitetura AWS via Terraform]
        ALB[Load Balancer\nHTTPS / TLS 1.2+] --> EC2[EC2 t3.micro\nContainer non-root]
        SM[(AWS Secrets Manager)] -.->|Segredos| EC2
        IAM[IAM Role\nMenor Privilégio] -.-> EC2
        EC2 -->|stdout / stderr| CW[CloudWatch Logs]
        CW -->|Erros 500 / CPU| SNS[Amazon SNS]
        SNS --> Alert[Alerta Slack / E-mail]
    end
```

---
## Como Rodar a Aplicação

### Rodando localmente (Linux / WSL)

```bash
# 1. Criar e ativar ambiente virtual
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# 2. Copiar variáveis de exemplo
cp .env.example .env

# 3. Rodar lint, testes e iniciar servidor
ruff check .
pytest
python app/manage.py runserver
```

> **Verificação:** Acesse `http://127.0.0.1:8000/health/` ou rode `curl -i http://127.0.0.1:8000/health/` para confirmar o retorno `HTTP/1.1 200 OK`.

### Rodando com Docker

```bash
# 1. Construir a imagem
docker build -t lacrei-saude-api:local .

# 2. Subir o container passando variáveis em tempo de execução (sem gravar segredos na imagem)
docker run -d --name lacrei-api -p 8000:8000 \
  -e SECRET_KEY="chave-local-apenas-para-teste" \
  -e DEBUG="False" \
  -e ALLOWED_HOSTS="localhost,127.0.0.1" \
  lacrei-saude-api:local

# 3. Testar resposta HTTP e visualizar logs
curl -i http://localhost:8000/health/
docker logs lacrei-api
```

---

##  Evidências da Execução

### 1. Container Docker em execução e Healthcheck (`200 OK`)
![Docker Run e Healthcheck](docs/01-docker-run-healthcheck.png)
**Execução do container `lacrei-saude-api:local` no Parrot OS (WSL), com `curl -i http://localhost:8000/health/` retornando `HTTP/1.1 200 OK`, payload `{"status": "ok", "service": "lacrei-saude-api"}` e headers de segurança (`X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`).**

### 2. Terraform Plan — Alarmes no CloudWatch
![Terraform CloudWatch Alarms](docs/02-terraform-cloudwatch-alarms.jpg)
**Plano do Terraform detalhando a criação dos alarmes `api_error_alarm` (dispara com 3 ou mais erros `ERROR/500` em 5 minutos) e `ec2_cpu_alarm` (CPU acima de 80% por 5 minutos).**

### 3. Terraform Plan — Tópico SNS de Alertas
![Terraform SNS Topic](docs/03-terraform-sns-topic.png)
**Plano do Terraform mostrando a criação do tópico `aws_sns_topic.alerts` (`lacrei-saude-alerts`) e da inscrição por e-mail (`aws_sns_topic_subscription.email_alerts`).**

### 4. Terraform Plan — Resumo dos Recursos e Outputs
![Terraform Plan Outputs](docs/04-terraform-plan-outputs.png)
**Resumo Final do `terraform plan` (`12 to add, 0 to change, 0 to destroy`) e os outputs configurados (`cloudwatch_log_group_name`, `security_group_id` e `sns_alerts_topic_arn`).**

### 5. Status do Container (`docker ps`) e Headers de Segurança
![Docker PS e Headers](docs/05-docker-ps-security-headers.png)
**Confirmação do container `lacrei-api` ativo na porta `8000` servindo a aplicação via `gunicorn`.**




---


## Estratégia de Deploy e Plano de Rollback
### Como o Deploy seria realizado em Produção (AWS)
1. **Provisionamento da Infraestrutura:** Execução de `terraform init` e `terraform apply` na pasta `infra/` para criar a instância EC2 (`t3.micro`), *Security Groups* restritivos, *IAM Instance Profile*, cofre no *Secrets Manager*, *CloudWatch Log Group* e tópico *SNS*.
2. **Publicação da Imagem:** Após a aprovação de todos os jobs no GitHub Actions, a imagem Docker tagueada com o hash do commit (`lacrei-saude-api:<sha>`) é enviada para um registro privado (como o **Amazon ECR**).
3. **Injeção Segura de Segredos:** No momento da inicialização na instância EC2, o script de deploy busca `SECRET_KEY` e demais credenciais diretamente do **AWS Secrets Manager** via AWS CLI/IAM Role, injetando-as como variáveis de ambiente em memória sem gravar arquivos `.env` em disco.
4. **Exposição via HTTPS e Observabilidade:** O tráfego externo entra exclusivamente pelo **Application Load Balancer** com certificado TLS (AWS ACM) na porta 443, repassando requisições para o container na porta 8000 enquanto os logs (`stdout`/`stderr`) fluem em tempo real para o **Amazon CloudWatch**.

---

## Registro de Erros, Decisões Técnicas, Melhorias Futuras e Uso de IA

### Erros Encontrados e Soluções Aplicadas
* **Indentação YAML na pipeline:** Ao criar o `.github/workflows/ci-secops.yml`, os itens de lista (`- name:`) ficaram sem recuo à esquerda, causando falha imediata de leitura no GitHub Actions. O problema foi diagnosticado inspecionando o arquivo no terminal (`cat`), corrigido e validado.
* **Bloqueio de runner por cota da conta gratuita:** Todos os comandos da esteira (`ruff check .`, `pytest`, `docker build` e `terraform validate`) foram testados e aprovados localmente no Parrot OS. Na execução remota, os *runners* hospedados do GitHub bloquearam o início dos jobs por restrição administrativa de faturamento/cota da conta gratuita (`account is locked due to a billing issue`), sem relação com o código da aplicação.
* **Validação offline do `terraform plan`:** Como o ambiente local não possui credenciais ativas da AWS, o `terraform plan` falhava ao tentar consultar a API STS. Foram adicionadas as flags oficiais de simulação (`skip_credentials_validation`, `skip_metadata_api_check` e `skip_requesting_account_id`) em `infra/providers.tf`, permitindo gerar e comprovar o plano completo de criação dos alarmes do CloudWatch e tópicos SNS sem gerar custos.

### Decisões Técnicas Tomadas
* **Imagem `python:3.13-slim` + usuário não-root (`appuser`):** Escolhida para reduzir o tamanho final da imagem, diminuir vulnerabilidades de pacotes desnecessários e impedir escalonamento de privilégio caso a aplicação sofra algum ataque.
* **Logs direcionados para `stdout`/`stderr`:** Em vez de salvar arquivos `.log` dentro do container, o Django foi configurado para enviar logs direto para a saída padrão, facilitando a coleta nativa pelo driver `awslogs` do Docker para o CloudWatch.
* **Ruff como linter e SAST unificado:** Adotado por substituir múltiplas ferramentas (`flake8`, `isort` e regras básicas do `bandit`) com execução instantânea na esteira CI.

### Melhorias Futuras Propostas
* **Migração para Amazon ECS Fargate:** Substituir a instância EC2 única por containers gerenciados sem servidor (*serverless*) com *Auto Scaling* automático.
* **Scan de vulnerabilidades de imagem com Trivy:** Adicionar uma etapa no GitHub Actions para inspecionar pacotes do sistema operacional dentro da imagem Docker antes do deploy.
* **Autenticação federada via OIDC:** Configurar **GitHub Actions OIDC** com a AWS IAM para eliminar completamente chaves estáticas na publicação de imagens e aplicação do Terraform.
* **Testes DAST automatizados:** Incluir varredura dinâmica com **OWASP ZAP** contra o ambiente de homologação antes da promoção para produção.
---

## Processo de Desenvolvimento, Ajustes e Uso de IA

Este projeto foi desenvolvido e validado passo a passo em ambiente **Parrot OS (WSL)**, utilizando ferramentas de IA generativa (**Gemini** e **Antigravity**) como apoio na estruturação inicial dos arquivos e documentação, com revisão manual em todas as etapas:

* **Revisão e correção do YAML da esteira:** Durante a configuração do `.github/workflows/ci-secops.yml`, identifiquei pelo terminal (`cat`) que os itens de lista (`- name:`) estavam sem indentação, o que impedia a leitura do workflow. O arquivo foi corrigido e validado localmente.
* **Diagnóstico do GitHub Actions:** Todos os comandos da esteira (`ruff check .`, `pytest`, `docker build` e `terraform validate`) foram testados e aprovados localmente. Na execução remota, os *runners* gratuitos do GitHub bloquearam o início dos jobs por restrição administrativa de cota/faturamento da conta (`account is locked due to a billing issue`), sem relação com o código.
* **Validação offline do Terraform:** Para visualizar e comprovar a criação dos alarmes do CloudWatch e tópicos SNS sem expor chaves reais ou gerar custos na AWS, configurei as flags oficiais de simulação local no `infra/providers.tf` e executei o `terraform plan`.
* **Conformidade LGPD:** Nenhuma credencial, token ou dado pessoal foi compartilhado nos prompts utilizados durante o desenvolvimento.

- ---

<p align="center">
  © 2026 Gisele Alencar
</p>
