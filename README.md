# Chakana

*[Leer en español](README.es.md)*

A two-pane file manager for macOS, built for the AirPort Time Capsule on macOS versions
that no longer include AFP (macOS 27 and later).

Chakana has its own AFP client. It installs nothing on the Time Capsule.

The name comes from the *chakana*, the Andean cross; *chaka* means "bridge" in Quechua.

## Security

- **SRP sign-in**: your password never crosses the network, and the Time Capsule must
  prove that it knows it too. If the server does not offer SRP, Chakana will not connect.
- File contents travel **unencrypted** (AFP does not encrypt data).
  Use it on your local network only.
- **Chakana never overwrites your files, and deletes only what you choose.** Deleting always
  asks first: on this Mac items go to the Trash, on the Time Capsule (which has no Trash) the
  dialog warns that it is permanent, and Return never confirms it. Copies go to a temporary name first
  and only take their final name once complete (and verified, for uploads).

## Status

Step 1 of the plan: a command-line tool to test the connection.

```
swift build -c release
.build/release/chakana info 192.0.2.10
.build/release/chakana volumes 192.0.2.10
.build/release/chakana ls 192.0.2.10 Data
.build/release/chakana test 192.0.2.10 Data
.build/release/chakana cleanup 192.0.2.10 Data   # removes files left by an interrupted copy or test
.build/release/chakana rename 192.0.2.10 Data "Old name.txt" "New name.txt"   # never replaces an existing item
```

Requires the Xcode Command Line Tools (`xcode-select --install`).

`scripts/integration-test.sh` runs Chakana against a local Netatalk server in Docker, both directly
and through a proxy that answers reads in 256 KB pieces, as a real Time Capsule does.

## Languages

American English by default, and Spanish when it is your preferred language
(or with `CHAKANA_LANG=es`).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), including the privacy rules: never publish
real addresses, device names or other personal details.

## License

Chakana is free software under the [Apache License 2.0](LICENSE).

## Credits

SRP sign-in follows the [specification published by Netatalk](https://netatalk.io/spec/SRP_UAM).
