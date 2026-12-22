output "topico_entrada_arn" {
  description = "ARN do tópico SNS de entrada. Use para publicar uma mensagem de teste."
  value       = aws_sns_topic.entrada.arn
}

output "lambda_nome" {
  description = "Nome da função Lambda do Guardião de Custos."
  value       = aws_lambda_function.guardiao.function_name
}

output "orcamento_nome" {
  description = "Nome do orçamento mensal no AWS Budgets."
  value       = aws_budgets_budget.mensal.name
}
