{ selfLib, ... }:

{
  self.nixosTests.inject = {
    flake = true;

    value =
      { config, ... }:
      {
        containers.machine =
          { pkgs, ... }:
          {
            environment.systemPackages = [
              config.hostPkgs.${selfLib.overlays.namespace}.xym
              pkgs.e2fsprogs
              pkgs.util-linux
            ];

            # the installer does not run as root, so the test does not either
            users.users.installer.isNormalUser = true;
          };

        testScript = ''
          import shlex

          start_all()
          machine.wait_for_unit("multi-user.target")

          def installer(command):
              return f"runuser --login installer --command {shlex.quote(command)}"

          def inject(image, ddns="ddns.json"):
              return installer(
                  f"xym image inject {image} rpi4 --ddns-config {ddns}"
                  " --wifi-ssid xym-test --wifi-psk correct-horse"
                  " --password hunter-two-hunter"
              )

          # laid out like a real image: a firmware partition, then the root one
          machine.succeed(installer("truncate --size 96M image.img"))
          machine.succeed(installer(
              "printf 'label: dos\\nstart=1MiB, size=16MiB, type=b\\n"
              "start=17MiB, type=83\\n' | sfdisk image.img"
          ))
          machine.succeed(installer(
              "mkfs.ext4 -q -L NIXOS_SD -E offset=17825792 image.img 64M"
          ))
          machine.succeed(installer("""echo '{"settings": []}' > ddns.json"""))

          # twice, because a prepared image can be injected again
          machine.succeed(inject("image.img"))
          machine.succeed(inject("image.img"))

          def debugfs(request):
              return (
                  f"debugfs -R '{request}'"
                  " '/home/installer/image.img?offset=17825792'"
              )

          ddns = "/etc/xym/ddns-updater.json"
          wifi = "/etc/NetworkManager/system-connections/xym-wifi.nmconnection"
          password = "/etc/xym/password"

          with subtest("the files land where the image modules read them"):
              machine.succeed(debugfs(f"cat {ddns}") + " | grep settings")
              machine.succeed(debugfs(f"cat {wifi}") + " | grep ssid=xym-test")
              machine.succeed(debugfs(f"cat {password}") + " | grep -F '$6$'")
              machine.fail(debugfs(f"cat {password}") + " | grep hunter-two-hunter")

          with subtest("the secrets belong to root and only root reads them"):
              for path in [ddns, wifi, password]:
                  stat = machine.succeed(debugfs(f"stat {path}"))
                  t.assertRegex(stat, "User: +0 +Group: +0")
                  t.assertRegex(stat, "Mode: +0600")

          with subtest("everybody can pass through the directories, root owns them"):
              for path in ["/etc", "/etc/xym", "/etc/NetworkManager"]:
                  stat = machine.succeed(debugfs(f"stat {path}"))
                  t.assertRegex(stat, "User: +0 +Group: +0")
                  t.assertRegex(stat, "Mode: +0755")

          with subtest("the file system stays consistent"):
              machine.succeed(
                  "e2fsck -f -n '/home/installer/image.img?offset=17825792'"
              )

          with subtest("an image that cannot take the files is an error"):
              # random, because zeros take no space on ext4
              machine.succeed(installer("head --bytes 100M /dev/urandom > big.json"))
              machine.fail(inject("image.img", ddns="big.json"))
              machine.succeed(installer("truncate --size 32M empty.img"))
              machine.fail(inject("empty.img"))
        '';
      };
  };
}
