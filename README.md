# Puppet module ghstwhl-munin

[![Puppet Forge](https://img.shields.io/puppetforge/v/ghstwhl/munin.svg)](https://forge.puppet.com/modules/ghstwhl/munin)

## Overview

`ghstwhl-munin` configures [Munin](https://munin-monitoring.org/): the munin
master, the munin node, and the plugins that collect metrics. It is a
modernization of the original `ssm-munin` module, updated for Puppet 8 and 9
and for current operating systems while retaining the `munin::master`,
`munin::node`, and `munin::plugin` interfaces.

The module installs and configures munin, exports node definitions from each
monitored host and collects them on the master through PuppetDB, and manages
plugin installation and configuration. Parameters are Hiera data-driven, and
the only runtime dependency is `puppetlabs/stdlib`. It supports Ubuntu 24.04
and 26.04, Debian 12 and 13, FreeBSD 14 and 15, Arch Linux, and DragonFly BSD
6.2 and 6.4.

When the [puppetlabs/firewall](https://forge.puppet.com/modules/puppetlabs/firewall)
module is in use, `munin::node` automatically creates firewall rules for the
addresses and networks in `allow` to reach the node on `bind_port`. Firewall
support is optional and Linux-only: the module does not depend on
`puppetlabs/firewall`, and rules are created only when the `firewall` class
is already declared (declare it before `munin::node`), or when
`manage_firewall => true` is set.

## Module Description

This module installs the munin master using the `munin::master` class, munin
node using the `munin::node` class, and can install, configure and manage munin
plugins using the `munin::plugin` defined type.

Munin nodes are automatically exported by the munin nodes, and collected on the
munin master. (Requires PuppetDB.)

## Supported platforms

* Puppet 8 and 9
* Ubuntu 24.04 and 26.04
* Debian 12 and 13
* FreeBSD 14 and 15
* Arch Linux (rolling)
* DragonFly BSD 6.2 and 6.4

CentOS, Red Hat Enterprise Linux and Oracle Linux are no longer supported.

## Setup

Classify all nodes with `munin::node`, and classify at least one node with
`munin::master`. Use the `munin::plugin` defined type to control plugin
installation and configuration.

### Setup requirements

Munin should be available in the supported distributions' package
repositories.

The `munin::master` class does not manage any web server configuration. The
munin package installed might add some.

The munin node only accepts connections from the local host by default. If
your munin master is on a different host, add its addresses to the `allow`
parameter of `munin::node`.

### Firewall rules

If the [puppetlabs/firewall](https://forge.puppet.com/modules/puppetlabs/firewall)
module (version 7.0.0 or later) is in use, `munin::node` creates rules
allowing the addresses and networks in `allow` to connect to the munin node
on `bind_port`.

The module does not depend on puppetlabs/firewall. Rules are only created when
the `firewall` class has already been declared, or when
`manage_firewall => true` is set. Declare `firewall` before `munin::node`,
because Puppet can only detect classes that have already been evaluated:

```puppet
include firewall
include munin::node
```

Set `manage_firewall => false` to prevent the rules even when the `firewall`
class is declared. Regular expressions in `allow` cannot be expressed as
firewall sources and are ignored. Rules are only created on Linux; other
platforms need their firewall configured separately.

## Usage

On each node, include the `munin::node` class. This will install munin-node,
and export a node definition to PuppetDB that Puppet will collect on the munin
server.

Use the `allow` parameter to permit the munin server to connect. In this
example, `192.0.2.1` and `2001:db8::1` are the IP addresses of the munin
server.

```puppet
class { 'munin::node':
  allow => ['192.0.2.1', '2001:db8::1'],
}
```

On the munin server, include the `munin::master` class. This will collect the
node definitions from PuppetDB and configure munin to connect to nodes to
collect metrics.

To define additional nodes to collect metrics from, use the
`munin::master::node_definition` defined resource type, or pass a
`node_definitions` hash to `munin::master`.

```yaml
---
munin::master::node_definitions:
  foo.example.com:
    address: 192.0.2.12
  bar.example.com:
    address: 192.0.2.13
    config:
      - load.graph_future 30
      - load.load.trend yes
      - load.load.predict 86400,12
```

For advanced usage and additional examples, see the
[reference](REFERENCE.md).

## Development

Install the dependencies and run the test suite:

```sh
bundle install
bundle exec rake spec
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for more details.
