<?php
// Which version of a plugin or theme the init container `plugins` installs (README "Design"):
// wordpress.org's info answer on stdin, the version or range of the values as the argument.
// Prints the version, or names why there is none and exits 1. The ranges are in plugin-range.php.

require __DIR__ . '/plugin-range.php';

$info    = json_decode( stream_get_contents( STDIN ) );
$range   = $argv[1] ?? '';
$release = (string) ( $info->version ?? '' );

if ( '' === $release ) {
	fwrite( STDERR, "wordpress.org names no release\n" );
	exit( 1 );
}

$version = plugin_range_select( $release, array_keys( (array) ( $info->versions ?? array() ) ), $range );
if ( null === $version ) {
	fwrite( STDERR, "no release matches $range (release: $release)\n" );
	exit( 1 );
}
echo $version;
