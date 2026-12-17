# pinax (πίναξ, "catalogue", after Callimachus' Pinakes): how everything about an ancient work is connected, for the
# reading apps. Schema says what the records and links are; Licence which licences pinax accepts; Dataset reads the
# data folder; Validate checks it; Bundle assembles a bundle per work; Raw reads and writes JSON text.
# pinax/cli/main.roc is the CLI and docs/plans/pinax/README.md the design.
package [Bundle, Dataset, Licence, Raw, Schema, Validate] {}
