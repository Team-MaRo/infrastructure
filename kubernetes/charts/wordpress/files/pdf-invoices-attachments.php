<?php
/**
 * Plugin Name: PDF invoice attachments in the pod
 * Description: Writes the invoice PDFs PDF Invoices & Packing Slips attaches to WooCommerce mails into the pod instead of the uploads bucket.
 */

// README "WooCommerce": the plugin's temporary files live under the uploads, which S3-Uploads puts
// in the bucket, so the PDF for a mail was written to s3://. WordPress's mailer refuses any
// attachment path with a scheme (PHPMailer::isPermittedPath) and drops it without an error, so
// every order mail went out without its invoice. Only the attachments move. The plugin creates
// the directory itself, but with a plain mkdir that makes one level only, so it sits right
// under /tmp.
add_filter( 'wpo_wcpdf_tmp_path_attachments', fn() => '/tmp/wpo_wcpdf-attachments/' );
