# Skyward Core

What [Skyward API](../skyward-api/README.md) and [Skyward ORM](../skyward-orm/README.md) share: the `Skyward` namespace, the `skyward` command and the reading of your RBS types. You don't add it to your Gemfile, because each of them depends on it.

Every Skyward gem raises `Skyward::Core::BootError` when your app can't boot, saying why.

To use Skyward, start with [the `skyward` gem](../skyward/README.md).
