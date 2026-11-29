# main.tf — Lab 1: host the React app as an S3 website.
#
#   Browser --HTTP--> S3 bucket with "static website hosting" (the app's files)
#
# This is the same website you clicked together by hand in Lab 0,
# written as code.

# Block 1: the bucket that stores the website's files.
resource "aws_s3_bucket" "site" {
  # Bucket names are unique across ALL of AWS, so we add the account ID.
  bucket = "${local.prefix}-site-${local.account_id}"

  # Lets "terraform destroy" delete the bucket even when files are in it.
  force_destroy = true
}

# Block 2: turn the bucket into a simple web server.
# (Lab 0: Properties -> Static website hosting -> Enable)
resource "aws_s3_bucket_website_configuration" "site" {
  bucket = aws_s3_bucket.site.id

  index_document {
    suffix = "index.html" # what to serve for http://.../
  }

  # React is a "single-page app": a path like /about isn't a real file.
  # Serving index.html instead lets React show the right page.
  error_document {
    key = "index.html"
  }
}

# Block 3: allow a public read policy on this bucket.
# (Lab 0: untick "Block all public access")
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false # allow the policy in block 4
  restrict_public_buckets = false
}

# Block 4: let anyone READ the files, and nothing else.
# (Lab 0: Permissions -> Bucket policy)
resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "PublicReadWebsite"
      Effect    = "Allow"
      Principal = "*"                           # anyone on the internet
      Action    = "s3:GetObject"                # read files only
      Resource  = "${aws_s3_bucket.site.arn}/*" # every file in this bucket
    }]
  })

  # The public access block (block 3) must allow public policies first.
  depends_on = [aws_s3_bucket_public_access_block.site]
}
