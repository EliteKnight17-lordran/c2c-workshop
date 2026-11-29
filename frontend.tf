# frontend.tf — Lab 1: host the React app.
#
#   Browser --HTTPS--> CloudFront (global cache) --private--> S3 bucket (app files)
#
# CloudFront is a cache, like the cache in your Computer Architecture
# memory hierarchy, but spread over data centers around the world.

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

# Block ALL public access. Visitors never talk to S3 directly; only
# CloudFront may read the files (see the bucket policy below).
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# 2. Origin Access Control (OAC): CloudFront's "ID badge" for reading S3.
#    CloudFront signs every request to the bucket, so S3 knows it's really
#    our CloudFront distribution asking.
# ---------------------------------------------------------------------------
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "${local.prefix}-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# AWS ready-made settings, looked up by name (we don't create these).
data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized" # caches files at the edge for up to a day
}

data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy" # adds standard browser security headers
}

# ---------------------------------------------------------------------------
# 3. CloudFront distribution: the public HTTPS URL for your site.
#    Takes several minutes to deploy. Explain state while you wait!
# ---------------------------------------------------------------------------
resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  comment             = "${local.prefix} profile page"
  default_root_object = "index.html"     # what to serve for https://.../
  price_class         = "PriceClass_200" # edge locations incl. Asia, not the priciest ones

  # Where CloudFront fetches files from: our private S3 bucket.
  origin {
    origin_id                = "s3-site"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id           = "s3-site"
    viewer_protocol_policy     = "redirect-to-https" # http:// is upgraded to https://
    allowed_methods            = ["GET", "HEAD"]     # a static site is read-only
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
  }

  # React is a "single-page app": a path like /about isn't a real file in S3.
  # S3 answers 403/404, and we send back index.html instead (status 200) so
  # React can show the right page. Without this, refreshing a route breaks.
  custom_error_response {
    error_code         = 403
    response_code      = 200
    response_page_path = "/index.html"
  }

  custom_error_response {
    error_code         = 404
    response_code      = 200
    response_page_path = "/index.html"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none" # anyone in the world may visit
    }
  }

  # Use CloudFront's free *.cloudfront.net HTTPS certificate.
  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

# ---------------------------------------------------------------------------
# 4. Bucket policy: "only THIS CloudFront distribution may read files".
#    Least privilege: no other distribution, user or website gets in.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "site_bucket" {
  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.site.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id
  policy = data.aws_iam_policy_document.site_bucket.json

  # Apply the public access block first, so the bucket is never briefly open.
  depends_on = [aws_s3_bucket_public_access_block.site]
}
