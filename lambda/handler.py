"""Guardião de Custos na AWS.

Recebe o alerta do AWS Budgets (via SNS de entrada), consulta o
Cost Explorer para descobrir os serviços que mais custaram no mês
e publica um resumo claro no SNS de saída (e-mail).
"""

import calendar
import json
import os
from datetime import date

import boto3

ce = boto3.client("ce", region_name="us-east-1")
sns = boto3.client("sns")

OUTPUT_TOPIC_ARN = os.environ["OUTPUT_TOPIC_ARN"]
MONTHLY_LIMIT_USD = float(os.environ.get("MONTHLY_LIMIT_USD", "20"))


def top_services(limit=3):
    """Retorna (gasto_total, [(servico, valor), ...]) do mês atual."""
    today = date.today()
    start = today.replace(day=1).isoformat()
    last_day = calendar.monthrange(today.year, today.month)[1]
    end = today.replace(day=last_day).isoformat()

    response = ce.get_cost_and_usage(
        TimePeriod={"Start": start, "End": end},
        Granularity="MONTHLY",
        Metrics=["UnblendedCost"],
        GroupBy=[{"Type": "DIMENSION", "Key": "SERVICE"}],
    )

    services = []
    for group in response["ResultsByTime"][0]["Groups"]:
        name = group["Keys"][0]
        amount = float(group["Metrics"]["UnblendedCost"]["Amount"])
        if amount > 0:
            services.append((name, amount))

    services.sort(key=lambda item: item[1], reverse=True)
    total = sum(amount for _, amount in services)
    return total, services[:limit]


def lambda_handler(event, context):
    # Mensagem original do Budgets (texto), só para referência no e-mail.
    budget_message = ""
    try:
        budget_message = event["Records"][0]["Sns"]["Message"]
    except (KeyError, IndexError, TypeError):
        pass

    total, top = top_services()
    percent = (total / MONTHLY_LIMIT_USD * 100) if MONTHLY_LIMIT_USD else 0

    lines = [
        "Alerta do Guardião de Custos na AWS",
        "",
        f"Limite mensal definido: US$ {MONTHLY_LIMIT_USD:,.2f}",
        f"Gasto no mês até agora: US$ {total:,.2f} ({percent:.0f}% do limite)",
        "",
        "Serviços que mais custaram neste mês:",
    ]
    if top:
        for name, amount in top:
            lines.append(f"  - {name}: US$ {amount:,.2f}")
    else:
        lines.append("  - Nenhum custo registrado ainda neste mês.")

    if budget_message:
        lines += ["", "Mensagem original do AWS Budgets:", budget_message]

    sns.publish(
        TopicArn=OUTPUT_TOPIC_ARN,
        Subject=f"[Guardião de Custos] US$ {total:,.2f} de US$ {MONTHLY_LIMIT_USD:,.2f} neste mês",
        Message="\n".join(lines),
    )
    return {"statusCode": 200, "body": json.dumps({"total_usd": total})}
