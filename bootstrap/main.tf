# BOOTSTRAP · Bucket del estado de los entornos (estado LOCAL, como en el módulo 3)

resource "aws_s3_bucket" "estado" {
  bucket        = "${var.prefijo}-tfstate-proyecto"
  force_destroy = true # en el curso, para poder borrarlo; en producción, nunca
}

resource "aws_s3_bucket_versioning" "estado" {
  bucket = aws_s3_bucket.estado.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Excepción justificada (AWS-0132): el estado se cifra con SSE-S3 (AES256, clave
# gestionada por S3) y no con una clave KMS propia. El bucket es privado, versionado
# y con bloqueo del acceso público; una CMK añadiría coste y gestión de claves que
# no compensan en el curso. En producción: aws:kms con una CMK y rotación.
#trivy:ignore:AWS-0132
resource "aws_s3_bucket_server_side_encryption_configuration" "estado" {
  bucket = aws_s3_bucket.estado.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "estado" {
  bucket = aws_s3_bucket.estado.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
