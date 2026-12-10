<?php
/**
 * Plugin Name: PDF invoices in Swiss German
 * Description: Gives PDF Invoices & Packing Slips the German translation on a de_CH site, written with ss.
 */

// README "WooCommerce": the plugin has no de_CH translation and WordPress does not fall back from
// de_CH to de_DE, so a de_CH shop's invoices came out in English. The plugin picks its translation
// file through plugin_locale (also when it reloads it for an emailed invoice), so de_CH takes the
// de_DE file, and Switzerland writes ss for ß. Goes once translate.wordpress.org ships a de_CH pack.
// Priority 20: for a customer's mail WooCommerce adds its own plugin_locale filter (get_locale, at
// 10, wc_switch_to_site_locale) after this one, which would hand back de_CH and an English invoice.
const PDF_INVOICES_DOMAIN = 'woocommerce-pdf-invoices-packing-slips';

$pdf_invoices_swiss = false;

add_filter(
	'plugin_locale',
	function ( $locale, $domain ) use ( &$pdf_invoices_swiss ) {
		if ( PDF_INVOICES_DOMAIN !== $domain ) {
			return $locale;
		}
		$pdf_invoices_swiss = 'de_CH' === $locale;
		return $pdf_invoices_swiss ? 'de_DE' : $locale;
	},
	20,
	2
);

$pdf_invoices_ss = function ( $translation ) use ( &$pdf_invoices_swiss ) {
	return $pdf_invoices_swiss ? str_replace( 'ß', 'ss', $translation ) : $translation;
};
foreach ( array( 'gettext', 'ngettext', 'gettext_with_context', 'ngettext_with_context' ) as $pdf_invoices_hook ) {
	add_filter( $pdf_invoices_hook . '_' . PDF_INVOICES_DOMAIN, $pdf_invoices_ss );
}
