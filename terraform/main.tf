terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# SNS: tópico de entrada (Budgets publica) e de saída (e-mail recebe)
# ---------------------------------------------------------------------------

resource "aws_sns_topic" "entrada" {
  name = "guardiao-custos-entrada"
}

resource "aws_sns_topic" "saida" {
  name = "guardiao-custos-saida"
}

# Só o serviço AWS Budgets, desta conta, pode publicar no tópico de entrada.
resource "aws_sns_topic_policy" "entrada" {
  arn = aws_sns_topic.entrada.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "PermitirBudgetsPublicar"
      Effect    = "Allow"
      Principal = { Service = "budgets.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.entrada.arn
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

# Assinatura de e-mail: a AWS envia um e-mail de confirmação; clique nele.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.saida.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------------------------------------------------------------------
# Lambda: consulta o Cost Explorer e monta o resumo
# ---------------------------------------------------------------------------

data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/../lambda/handler.py"
  output_path = "${path.module}/lambda.zip"
}

resource "aws_iam_role" "lambda" {
  name = "guardiao-custos-lambda"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Mínimo privilégio: ler custos, publicar só no tópico de saída, gravar logs.
resource "aws_iam_role_policy" "lambda" {
  name = "guardiao-custos-lambda-minimo"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "LerCostExplorer"
        Effect   = "Allow"
        Action   = ["ce:GetCostAndUsage"]
        Resource = "*"
      },
      {
        Sid      = "PublicarNoTopicoDeSaida"
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.saida.arn
      },
      {
        Sid    = "LogsNoCloudWatch"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
        ]
        Resource = "arn:aws:logs:*:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/guardiao-de-custos:*"
      },
    ]
  })
}

resource "aws_lambda_function" "guardiao" {
  function_name    = "guardiao-de-custos"
  role             = aws_iam_role.lambda.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      OUTPUT_TOPIC_ARN  = aws_sns_topic.saida.arn
      MONTHLY_LIMIT_USD = tostring(var.monthly_limit_usd)
    }
  }
}

resource "aws_sns_topic_subscription" "lambda" {
  topic_arn = aws_sns_topic.entrada.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.guardiao.arn
}

resource "aws_lambda_permission" "sns" {
  statement_id  = "PermitirSNSInvocar"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.guardiao.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.entrada.arn
}

# ---------------------------------------------------------------------------
# AWS Budgets: alertas em 50%, 80% e 100% do limite mensal
# ---------------------------------------------------------------------------

resource "aws_budgets_budget" "mensal" {
  name         = "guardiao-de-custos-mensal"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = [50, 80, 100]
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      notification_type          = "ACTUAL"
      subscriber_sns_topic_arns  = [aws_sns_topic.entrada.arn]
    }
  }
}
