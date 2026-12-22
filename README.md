# Guardião de Custos na AWS

Sistema de alertas automáticos de custo na AWS: quando o gasto mensal da
conta passa de 50%, 80% e 100% de um limite definido, um e-mail chega
dizendo quanto já foi gasto e quais foram os 3 serviços que mais custaram
no mês. Tudo provisionado com Terraform.

## Arquitetura

```
AWS Budgets ──> SNS (entrada) ──> Lambda (Python) ──> SNS (saída) ──> E-mail
                                       │
                                       └──> Cost Explorer (top 3 serviços)
```

- **AWS Budgets** monitora o custo mensal e dispara os alertas.
- **Lambda em Python** recebe o alerta, consulta o Cost Explorer e monta
  um resumo claro.
- **IAM de mínimo privilégio**: a Lambda só lê custos, publica no tópico
  de saída e grava logs. Nada além disso.
- **Terraform** cria tudo: orçamento, tópicos, Lambda, permissões e logs.

## Custo

Praticamente zero. Os dois primeiros orçamentos do AWS Budgets são
gratuitos, Lambda e SNS têm camada gratuita ampla, e o Cost Explorer
cobra US$ 0,01 por requisição de API — ou seja, centavos por alerta.

## Como rodar

Pré-requisitos: conta AWS com MFA, AWS CLI configurada e Terraform
instalado.

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# edite o terraform.tfvars: seu e-mail e o limite mensal em dólares

terraform init
terraform plan    # revise o plano antes de aplicar
terraform apply
```

Depois do `apply`, a AWS envia um e-mail de confirmação da assinatura
do SNS. **Clique no link de confirmação**, senão os alertas não chegam.

## Como testar sem esperar o gasto subir

Publique uma mensagem de teste no tópico de entrada (o ARN aparece no
output do Terraform):

```bash
aws sns publish \
  --topic-arn <topico_entrada_arn> \
  --message "Teste manual do Guardião de Custos" \
  --region us-east-1
```

Em segundos, o e-mail de resumo deve chegar com o gasto do mês e o
top 3 de serviços. Se não chegar, confira os logs no CloudWatch, no
grupo `/aws/lambda/guardiao-de-custos`.

## Como remover

```bash
cd terraform
terraform destroy
```

## Decisões de segurança

- Nenhuma chave de acesso no código; a Lambda usa papel IAM próprio.
- A política do tópico de entrada só aceita publicação do serviço
  AWS Budgets, e apenas desta conta.
- Estado do Terraform e `terraform.tfvars` fora do Git (`.gitignore`).
- Região `us-east-1`, onde Budgets e Cost Explorer operam.

## Próximos passos (versão 2)

- Alertas por serviço específico e por tag de projeto.
- Relatório semanal automático de custos.
- Detecção de recursos ociosos (volumes EBS sem uso, snapshots antigos,
  IPs elásticos parados) com sugestão de economia.
