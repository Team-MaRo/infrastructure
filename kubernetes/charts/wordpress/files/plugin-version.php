<?php
// Which version of a plugin or theme the init container `plugins` installs (README "Design"):
// wordpress.org's info answer on stdin, the version or range of the values as the first argument,
// versions whose download is missing as the others. Prints the version, or names why there is none
// and exits 1. The ranges are in plugin-range.php.

require __DIR__ . '/plugin-range.php';

$info    = json_decode( stream_get_contents( STDIN ) );
$range   = $argv[1] ?? '';
$missing = array_slice( $argv, 2 );
$release = (string) ( $info->version ?? '' );

if ( '' === $release ) {
	fwrite( STDERR, "wordpress.org names no release\n" );
	exit( 1 );
}

$versions = array_diff( array_map( 'strval', array_keys( (array) ( $info->versions ?? array() ) ) ), $missing );
$version  = plugin_range_select( $release, $versions, $range, in_array( $release, $missing, true ) );
if ( null === $version ) {
	fwrite( STDERR, "no release matches $range (release: $release" . ( $missing ? ', no file for ' . implode( ', ', $missing ) : '' ) . ")\n" );
	exit( 1 );
}
echo $version;
