output "urls" {
  description = "URL de cada servidor"
  value       = { for k, s in module.web : k => s.url }
}

output "bucket_logs" {
  description = "Nombre del bucket de logs de producción"
  value       = module.logs.bucket
}
