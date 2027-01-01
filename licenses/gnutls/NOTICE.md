# GnuTLS and linked libraries in the Exevery ARM64 runtime

Wine's crypt32 and secur32 components use the GnuTLS shared library for
certificate handling and encrypted connections. These libraries come from
the Mach9 v0.4.0 distribution. SHA256SUMS identifies the copies in
wine/lib/external. The GnuTLS command line programs are not included.

| Library | Source version | Library license |
|---|---|---|
| libgnutls.30.dylib | [GnuTLS 3.8.13](https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.13.tar.xz), Homebrew revision 2 | LGPL-2.1-or-later |
| libnettle.9.dylib and libhogweed.7.dylib | [Nettle 4.0](https://ftp.gnu.org/gnu/nettle/nettle-4.0.tar.gz) | LGPL-3.0-or-later or GPL-2.0-or-later |
| libgmp.10.dylib | [GMP 6.3.0](https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz) | LGPL-3.0-or-later or GPL-2.0-or-later |
| libidn2.0.dylib | [Libidn2 2.3.8](https://ftp.gnu.org/gnu/libidn/libidn2-2.3.8.tar.gz) | LGPL-3.0-or-later or GPL-2.0-or-later, see also Unicode.txt |
| libunistring.5.dylib | [Libunistring 1.5](https://ftp.gnu.org/gnu/libunistring/libunistring-1.5.tar.gz) | LGPL-3.0-or-later or GPL-2.0-or-later |
| libtasn1.6.dylib | [Libtasn1 4.21.0](https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz) | LGPL-2.1-or-later |
| libintl.8.dylib | [GNU gettext 1.0](https://ftp.gnu.org/gnu/gettext/gettext-1.0.tar.gz), libintl | LGPL-2.1-or-later |
| libp11-kit.0.dylib | [p11-kit 0.26.6](https://github.com/p11-glue/p11-kit/releases/download/0.26.6/p11-kit-0.26.6.tar.xz) | BSD-3-Clause and individual file notices in p11-kit.txt |

GnuTLS includes work by the Free Software Foundation, Red Hat and the
GnuTLS contributors. Copyright in each library remains with its respective
authors. The Homebrew recipe applies [this upstream change to the CRAU
header](https://gitlab.com/gnutls/gnutls/-/commit/29c2027c963cf559817d0da37c1fc2efd0c1bd6a.diff).
Library references use paths relative to the runtime's loader.

Exevery uses the LGPL option for dual-licensed libraries listed above.
The GnuTLS README explains the additional terms for binaries linked to
Nettle and GMP. The LGPL version 3 terms apply to this combination.
See [LGPL 2.1](LGPL-2.1.txt), [LGPL 3](LGPL-3.0.txt) and the
[GPL 3 text incorporated by LGPL 3](GPL-3.0.txt).

These libraries are provided without warranty to the extent permitted by
law. Exevery places no restriction on modification of the LGPL libraries
or reverse engineering to debug those modifications. For corresponding
source, patches and build or relinking information, contact
support@exevery.app with the runtime revision.
