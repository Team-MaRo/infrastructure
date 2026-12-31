<?php
/**
 * Plugin Name: Captcha through Cap
 * Description: The settings of Privacy CAPTCHA for Cap, and what happens while Cap is down.
 */

// Cap inside the cluster, past Cloudflare: asked only whether it is up.
const CAPTCHA_HEALTH = 'http://cap.cap.svc/health';

// README "Captcha": whatever someone can send without being logged in is checked, nothing after
// the login. Every form is on, so one that goes online later is protected from its first day. The
// address and the keys are constants in WORDPRESS_CONFIG_EXTRA.
function captcha_settings( $settings ) {
	$settings                 = is_array( $settings ) ? $settings : array();
	$settings['display_mode'] = 'inline';
	// Cap's script runs in a frame that cannot read the page.
	$settings['isolate_frame']       = true;
	$settings['fail_open']           = true;
	$settings['fail_open_overrides'] = array();
	$settings['wpforms_protect_all'] = true;
	$settings['integrations']        = array_fill_keys(
		array(
			'comments',
			'login',
			'lost_password',
			'registration',
			'wpforms',
			'woocommerce',
			'woocommerce_checkout',
			'woocommerce_login',
			'woocommerce_lost_password',
			'woocommerce_registration',
		),
		true
	);
	return $settings;
}
add_filter( 'option_cap_captcha_settings', 'captcha_settings' );
add_filter( 'default_option_cap_captcha_settings', 'captcha_settings', 20 );

add_filter(
	'cap_captcha_protect',
	function ( $on ) {
		return $on && ! is_user_logged_in();
	}
);

// While Cap is down the browser gets no token, and the plugin refuses a missing one even with
// fail_open - the break-glass login included. So a missing token is let through, but only when
// Cap itself does not answer; leaving the token out gains a bot nothing.
add_filter(
	'cap_captcha_require_token',
	function ( $required ) {
		$response = wp_remote_get( CAPTCHA_HEALTH, array( 'timeout' => 3 ) );
		if ( 200 === wp_remote_retrieve_response_code( $response ) ) {
			return $required;
		}
		error_log( 'Captcha: Cap does not answer, a form was accepted without a check' );
		return false;
	}
);

// WPForms' own captcha would come on top.
add_filter(
	'option_wpforms_settings',
	function ( $settings ) {
		return is_array( $settings ) ? array_merge( $settings, array( 'captcha-provider' => 'none' ) ) : $settings;
	}
);

// The plugin brings no Swiss German and no Spanish: our texts, one file per language, loaded again
// at every locale change for Polylang.
function captcha_load_texts( $locale = null ) {
	$language = substr( $locale ? $locale : determine_locale(), 0, 2 );
	unload_textdomain( 'privacy-captcha-for-cap' );
	load_textdomain( 'privacy-captcha-for-cap', WPMU_PLUGIN_DIR . "/captcha-languages/captcha-$language.mo" );
}
add_action( 'init', 'captcha_load_texts' );
add_action( 'change_locale', 'captcha_load_texts' );
