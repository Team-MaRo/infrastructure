<?php
/**
 * Plugin Name: Mail hostname
 * Description: Sends mail with the site's own hostname in its Message-ID and SMTP greeting.
 */

// README "Mail through mailomat": without a hostname PHPMailer takes nginx's SERVER_NAME, which is
// not one, or the pod's name, so a mail carried "@localhost.localdomain" or "@web-…" in its
// Message-ID and greeted the SMTP server that way - a mark of a badly configured sender to spam
// filters.
add_action(
	'phpmailer_init',
	function ( $phpmailer ) {
		$phpmailer->Hostname = (string) wp_parse_url( home_url(), PHP_URL_HOST );
	}
);
