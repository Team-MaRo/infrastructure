<?php
// Which version of a plugin or theme a version or range of the values selects (README "Design"),
// from the release wordpress.org names and the versions it lists. Shared by the init container
// `plugins` (plugin-version.php), which installs it, the daily check (vulnerability-check.php),
// which notes when it is newer than the installed one, and the metrics script
// (vulnerability-metrics.php), which reports it while the running pod has not installed it.
//
//   (empty)            the release wordpress.org names, or the newest before it when that one has
//                      no file ($release_missing)
//   5, 5.12, 5.12.3    the newest release that is it or starts with it plus "."
//   ~5.12.3            the newest 5.12.x from 5.12.3 on
//   ^5.12.3            the newest 5.x from 5.12.3 on (^0.7.1: 0.7.x, as npm counts it)
//
// Null when no release matches.
function plugin_range_select( $release, $versions, $range, $release_missing = false ) {
	if ( '' === $range && ! $release_missing ) {
		return $release;
	}

	$operator = preg_match( '/^[~^]/', $range ) ? $range[0] : '';
	$base     = ltrim( $range, '~^' );
	$parts    = explode( '.', $base );
	if ( '~' === $operator ) {
		$prefix = implode( '.', array_slice( $parts, 0, 2 ) );
	} elseif ( '^' === $operator ) {
		$significant = count( $parts );
		foreach ( $parts as $i => $part ) {
			if ( '0' !== $part ) {
				$significant = $i + 1;
				break;
			}
		}
		$prefix = implode( '.', array_slice( $parts, 0, $significant ) );
	} else {
		$prefix = $base;
	}

	// Tags newer than the release are not released yet; a letter marks a pre-release (16.4-beta).
	$candidates = array_filter(
		array_map( 'strval', $versions ),
		fn( $v ) => ! preg_match( '/[a-z]/i', $v )
			&& version_compare( $v, $release, '<=' )
			&& ( '' === $range || $v === $prefix || str_starts_with( $v, $prefix . '.' ) )
			&& ( '' === $operator || version_compare( $v, $base, '>=' ) )
	);
	if ( ! $candidates ) {
		return null;
	}
	usort( $candidates, 'version_compare' );
	return end( $candidates );
}

// Whether version $a is newer than $b. A plugin's header may leave out a trailing .0 its tag has
// (6.0 for 6.0.0), so trailing .0s count for nothing.
function plugin_range_newer( $a, $b ) {
	$trim = fn( $v ) => preg_replace( '/(\.0+)+$/', '', (string) $v );
	return version_compare( $trim( $a ), $trim( $b ), '>' );
}
