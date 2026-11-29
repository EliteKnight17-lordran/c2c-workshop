# Lab 0: Click it by hand (20 min)

Before writing any code, build a website the manual way in the AWS console, so
you know what Terraform automates in Lab 1.

**Files in this folder:** `index.html` (your page) and `bucket-policy.json` (a
permission you paste in step 6).

1. Open `console-lab/index.html` in VS Code, change the `EDIT ME` part (your
   name), save.
2. Sign in to the AWS console with your **invitation login** (the email from
   "Amazon Web Services"), then open the workshop project's **AWS Console**.
   Top right: set the region to **Asia Pacific (Sydney)**.
3. **Create a bucket:** search **S3** → **Create bucket**.
   - Bucket name: `c2c-YOUR_NAME-handmade-` plus 4 random digits, e.g.
     `c2c-student07-handmade-4821` (bucket names are unique worldwide).
   - Untick **Block all public access**, tick the "I acknowledge..." box.
   - **Create bucket**.
4. **Upload:** open your bucket → **Upload** → **Add files** → pick
   `console-lab/index.html` → **Upload**.
5. **Turn on website hosting:** **Properties** tab → **Static website hosting** →
   **Edit** → **Enable** → Index document: `index.html` → **Save changes**.
6. **Let the public read it:** **Permissions** tab → **Bucket policy** → **Edit** →
   paste `console-lab/bucket-policy.json`, replace `YOUR-BUCKET-NAME` with your
   bucket name → **Save changes**.
7. ✅ **Properties** tab → scroll to the bottom → open the **Bucket website
   endpoint**. That's your site, live on AWS!
8. **Delete it by hand:** go back to the bucket list, select your bucket →
   **Empty** (type `permanently delete`) → then **Delete** (type the bucket name).

**Count the clicks.** In Lab 1, you write the same website as four short blocks
of code. Terraform builds it in one command, the same way every time, for all 40
of you, and `terraform destroy` removes it in one more.

**Rule:** the console is for Lab 0 and for looking. Everything after this is
built with Terraform.

| Problem | Fix |
|---|---|
| "Bucket name already exists" | Change the 4 digits |
| Site shows 403 Forbidden | Bucket policy missing, `YOUR-BUCKET-NAME` not replaced, or public access still blocked; check `index.html` is in the bucket |
| No invitation email / can't sign in | Pair with a neighbour, or follow on the projector |

Next: [Lab 1: the frontend](../frontend/README.md)
