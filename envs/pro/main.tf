# ENTORNO PRO · Misma estructura que envs/dev/main.tf, con alta disponibilidad:
#   - dos zonas: eu-west-1a y eu-west-1b
#   - dos servidores, a y b, uno en cada subred
#   - el bucket de logs (módulo logs), que solo existe en este entorno

locals {
  entorno     = "pro"
  nombre_base = "${var.prefijo}-${local.entorno}"
  zonas       = ["eu-west-1a", "eu-west-1b"]

  servidores = {
    a = { mensaje = "Producción · servidor A" }
    b = { mensaje = "Producción · servidor B" }
  }

  # Reparte los servidores entre las subredes: a -> 1a, b -> 1b
  subred_de = { for i, k in keys(local.servidores) : k => i % length(local.zonas) }
}

module "red" {
  source = "../../modules/red"

  nombre   = local.nombre_base
  vpc_cidr = "10.0.0.0/16"
  zonas    = local.zonas
}

module "web" {
  source   = "../../modules/servidor_web"
  for_each = local.servidores

  nombre    = "${local.nombre_base}-${each.key}"
  vpc_id    = module.red.vpc_id
  subred_id = module.red.subred_publica_ids[local.subred_de[each.key]]
  mensaje   = each.value.mensaje
  ami_id    = var.ami_id

  depends_on = [module.red]
}

# Bucket de logs: privado, cifrado, versionado y con caducidad de los objetos
module "logs" {
  source = "../../modules/logs"

  nombre = "${local.nombre_base}-logs"
}
