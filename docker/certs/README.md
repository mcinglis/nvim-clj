Put extra CA certificates (PEM, one per `*.crt` file) here to have them trusted
inside the image, e.g. for a corporate TLS-intercepting proxy. They are
installed into the system store and the JDK trust store at build time.
