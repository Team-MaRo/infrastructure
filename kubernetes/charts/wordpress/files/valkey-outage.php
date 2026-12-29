<?php
// Keeps the site running while Valkey cannot be reached, and empties its database there before the
// cache is used again (README "When Valkey is down"). Not a plugin: wp-config.php loads it in
// php-fpm, before WordPress and Redis Object Cache's drop-in, hence $GLOBALS['wp_filter'].
//
// Two files on an emptyDir: `active` exists during an outage; `lock` is held shared by every
// request that runs without Valkey and exclusively by the one that empties the cache. So the cache
// is emptied only when nothing is left that could still change the database behind it. The kernel
// releases a lock when its request ends, however it ends.
( static function () {
	$marker = '/run/valkey-outage/active';
	$probed = '/run/valkey-outage/probed';

	$lock = static function ( $mode ) {
		static $file;
		$file = $file ?: @fopen( '/run/valkey-outage/lock', 'c' );
		return $file && flock( $file, $mode );
	};

	$GLOBALS['wp_filter']['redis_cache_danger_continue_without_redis_and_corrupt_data'][10][] = array(
		'accepted_args' => 2,
		'function'      => static function ( $continue, $exception ) use ( $marker, $lock ) {
			$known = is_file( $marker );
			// Valkey refusing the site - a wrong password, a missing right - is not an outage: it
			// keeps the error page. At login Predis reports that as a connection error too, as
			// "`AUTH` failed: ...".
			$refused = ! $exception instanceof Predis\Connection\ConnectionException
				|| preg_match( '/^`\w+` failed: /', $exception->getMessage() );
			if ( ! $known && $refused ) {
				return $continue;
			}
			if ( ! $lock( LOCK_SH ) || ! @touch( $marker ) ) {
				return $continue;
			}
			if ( ! $known ) {
				error_log( 'Valkey cannot be reached, carrying on without the object cache.' );
			}
			return true;
		},
	);

	if ( ! is_file( $marker ) ) {
		return;
	}

	// One request every 5 seconds looks whether Valkey answers again - anything, even an error -
	// before taking the lock, so a frozen Valkey delays that request alone.
	$answers = static function () use ( $probed ) {
		if ( time() - (int) @filemtime( $probed ) < 5 || ! @touch( $probed ) ) {
			return false;
		}
		$socket = @stream_socket_client( 'tcp://' . WP_REDIS_HOST . ':6379', $code, $message, 1 );
		if ( ! $socket ) {
			return false;
		}
		stream_set_timeout( $socket, 1 );
		return @fwrite( $socket, "PING\r\n" ) && false !== fgets( $socket );
	};

	$recover = $answers() && $lock( LOCK_EX | LOCK_NB );
	if ( ! $recover ) {
		// Waits while another request empties the cache.
		$lock( LOCK_SH );
	}

	clearstatcache();
	if ( ! is_file( $marker ) ) {
		$lock( LOCK_UN );
		return;
	}

	if ( ! $recover ) {
		define( 'WP_REDIS_DISABLED', true );
		return;
	}

	$GLOBALS['wp_filter']['redis_cache_dropin_connected'][10][] = array(
		'accepted_args' => 1,
		'function'      => static function ( $cache ) use ( $marker, $lock ) {
			if ( ! $cache->flush() ) {
				$lock( LOCK_SH );
				return;
			}
			unlink( $marker );
			$lock( LOCK_UN );
			error_log( 'Valkey is back, the object cache was emptied and is in use again.' );
		},
	);
} )();
