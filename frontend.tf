# frontend.tf — Lab 1: host the React app.
#
#   Browser --HTTP--> S3 bucket with "static website hosting" (app files)
#
# S3 can act as a simple web server for files that never change on the
# server side (HTML, JS, CSS, images), which is exactly what a React build is.
#
# Real-world note: production sites put CloudFront (a CDN: a global cache,
# like the cache in your Computer Architecture memory hierarchy) in front of
# the bucket for HTTPS and speed. Brand-new AWS accounts must be verified by
# AWS before they may use CloudFront, so this workshop serves straight from S3.

# ---------------------------------------------------------------------------
# 1. S3 bucket: stores the built React files (index.html, JS, CSS).
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "site" {
  # Bucket names are global across ALL of AWS, so we add the account ID.
  bucket = "${local.prefix}-site-${local.account_id}"

  # Lets "terraform destroy" delete the bucket even when files are in it.
  # Fine for a lab; in real work you would keep this false.
  force_destroy = true
}

# ---------------------------------------------------------------------------
# 2. Website hosting: turn the bucket into a simple web server.
# ---------------------------------------------------------------------------
resource "aws_s3_bucket_website_configuration" "site" {
  bucket = aws_s3_bucket.site.id

  # What to serve for http://.../
  index_document {
    suffix = "index.html"
  }

  # React is a "single-page app": a path like /about isn't a real file in S3.
  # Serving index.html instead lets React show the right page.
  error_document {
    key = "index.html"
  }
}

# ---------------------------------------------------------------------------
# 3. Let the public READ the files (and nothing else).
#    AWS blocks all public access by default. We open only "public policy"
#    and keep the old-style ACL switches blocked.
# ---------------------------------------------------------------------------
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false # allow the read-only policy below
  restrict_public_buckets = false
}

data "aws_iam_policy_document" "site_bucket" {
  statement {
    sid       = "PublicReadWebsite"
    actions   = ["s3:GetObject"] # read files only: nobody can upload or delete
    resources = ["${aws_s3_bucket.site.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"] # anyone on the internet
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id
  policy = data.aws_iam_policy_document.site_bucket.json

  # The public access block must allow public policies first.
  depends_on = [aws_s3_bucket_public_access_block.site]
}
