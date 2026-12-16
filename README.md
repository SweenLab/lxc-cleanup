<p align="center">
  <img src="assets/banner.png" alt="SweenLab" width="800">
</p>

# LXC Cleanup

Run this script as root **inside a Debian or Ubuntu container**. It reports disk usage before and after cleanup and shows the running version in the summary.

**Before you run it**, review the [script](scripts/lxc-cleanup.sh). It removes unused APT dependencies and purges their settings without prompting. When Docker is available, it also prunes all unused images and unused build cache.

## Quick start

```bash
bash <(curl -fsSLHAccept:application/vnd.github.raw "https://api.github.com/repositories/1498693880/contents/scripts/lxc-cleanup.sh?ref=main&t=$RANDOM")
```

This command downloads the current script from `main`. The random query parameter helps avoid cached downloads.

## What it cleans

- Clears APT caches, runs `apt-get autoremove --purge -y`, and removes leftover package configuration.
- Rotates system journals and removes archived entries older than seven days.
- Cleans temporary files according to system policy.
- Prunes unused Docker images and build cache when the daemon is available.

## Reading the summary

The seven lines show APT’s estimated savings, Docker’s reported savings, root disk usage before and after, build cache before and after, and total space reclaimed. The total measures the net change on `/`. Concurrent writes and separate filesystems can make it differ from the individual estimates. Unavailable readings show `N/A`. Errors remain visible.

[Releases](https://github.com/SweenLab/lxc-cleanup/releases) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
