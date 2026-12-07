🔓 Optional root is here: KernelSU Next

Googlebook OS now has an optional root option, built on KernelSU Next. It's off by default: nothing changes unless you turn it on.

⚠️ First, update to the latest NT release.
Root is only available from the latest NT build. Each release ships its own root image, matched to its kernel. Older versions are NOT supported, and flashing a root image from another version can break your lock screen or stop the tablet from booting.

How to enable root
1. Update to the latest NT release: Device helper → System update (switch the channel to "Not tested" if needed).
2. Open Device helper → Settings for tablet → System → Root.
3. Turn on "Root access" and tap "Restart now".
4. Install KernelSU Next Manager v3.4.2: tap "Download" in the same Root section (it opens the official GitHub release). Use exactly that version, because a newer or older manager shows a "version mismatch" error. Then use the manager to grant or deny root to each app.

Updates keep root
When you install a new update, the updater automatically applies the root image for the new version. After the first boot, Device helper asks for one more restart, and root is active again.

How to remove root
Device helper → Settings for tablet → System → Root → turn off "Root access" → Restart now. Your original boot image is restored.

Good to know
• Some apps (banking, Google Wallet, some games) may detect root and stop working.
• Root gives apps full control of the system: only grant it to apps you trust.
• If something goes wrong: flash the boot.img of your release with fastboot, and the tablet is back to normal.
