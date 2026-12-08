set quiet := true
set shell := ['bash', '-euo', 'pipefail', '-c']

mod kubernetes 'kubernetes'
mod talos      'talos'

[private]
default:
  just -l --list-submodules

# Bootstrap infrastructure
bootstrap:
  just talos
  just kubernetes
