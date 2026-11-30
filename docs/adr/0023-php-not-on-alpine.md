---
status: accepted
date: 2026-11-16
decision-makers: [D3strukt0r]
---

# PHP image base: Debian (glibc) instead of Alpine (musl)

## Context and Problem Statement

Most official PHP-based images come in two variants: Debian with glibc (`-fpm`,
`-fpm-trixie`) and Alpine with musl (`-fpm-alpine`). The Alpine variant is smaller. The cluster
runs PHP in WordPress, Matomo, phpMyAdmin and the old wedding API, and will run our own PHP
images.

Which C library should PHP images run on?

## Decision Drivers

- Request time on small nodes: PHP is the slowest part of every WordPress request.
- Image size matters little: the nodes pull an image once and share its layers
  ([0040](0040-image-pulls-spegel-zot.md)).

## Considered Options

- Debian (glibc) variants
- Alpine (musl) variants

## Decision Outcome

Chosen option: "Debian (glibc) variants", because PHP on musl is measurably slower. The admin,
2026-11-16: "we should avoid alpine, a coworker read once that fpm on alpine has slightly worse
performance". The sources found then:

- Alpine aports issue #14381: PHP 8.0 about 40 % slower on Alpine than on a glibc system in a
  simple benchmark; the time went into musl's `malloc`, `memchr` and `memcpy`.
- FrankenPHP's performance docs: "Avoid musl in production: prefer glibc builds" - PHP is slower
  with musl, especially in thread-safe (ZTS) builds, and some bugs only happen with musl.
- A PHP 7.4 test about 17 % slower in the median.

These are small, self-run tests, so 15-40 % is a rough range, not a measured figure for our
workloads.

Other interpreters (Python, for example) are likely affected the same way; they are checked per
case, not ruled by this record.

### Consequences

- Good, because PHP gets glibc's faster allocator and string functions.
- Good, because the musl-only bugs in php-src do not reach us.
- Bad, because the images are larger (tens of MB more per image, pulled once per node).
- Bad, because a few images offer only an Alpine variant; for PHP that means building our own.
  Images that do not run PHP are not covered by this record (the WordPress chart's
  `alpine/kubectl` CronJob, for example).

## Pros and Cons of the Options

### Debian (glibc)

- Good, because it is the variant PHP and its extensions are mostly built and tested on.
- Bad, because it is larger and carries more packages (more CVE noise in scanners).

### Alpine (musl)

- Good, because the image is small and its package set minimal.
- Bad, because of the slowdown above.
- Bad, because of musl-specific bugs (DNS resolver behaviour, locale and iconv differences)
  (researched 2026-11-30 for this record).

## More Information

- Alpine aports #14381, "Slow php 8.0.26 performance" (opened 2022-11-26, closed 2023-02-05):
  <https://gitlab.alpinelinux.org/alpine/aports/-/issues/14381>
- FrankenPHP, "Avoid musl in production":
  <https://frankenphp.dev/docs/performance/>
- php-src issues labelled musl:
  <https://github.com/php/php-src/issues?q=is%3Aissue+label%3ABug+musl>
- **Correction found 2026-11-30 for this record:** docker-library/php issue #1431, which was
  cited alongside the above, is about a 30-40 % CPU increase after the Debian base moved from
  bullseye to bookworm (glibc to glibc), not about Alpine. It is no evidence for this decision;
  the other sources stand. <https://github.com/docker-library/php/issues/1431>
