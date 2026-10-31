{ config, lib, ... }:
let
  home = config.users.users.armand.home;

  userSecret = envName: {
    owner = "armand";
    mode = "0600";
    path = "${home}/.secrets/${envName}";
  };

  userSecretsFromYaml = sopsFile: names:
    lib.genAttrs names (name: {
      inherit sopsFile;
      format = "yaml";
      key = name;
      owner = "armand";
      mode = "0400";
      path = "${home}/.secrets/${name}";
    });
in
{
  sops = {
    defaultSopsFile = ../../secrets/secrets.env;
    defaultSopsFormat = "dotenv";
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    secrets = {
      home_wifi_1 = {
        sopsFile = ../../secrets/home_wifi_1.env;
        restartUnits = [ "NetworkManager.service" ];
      };
      home_wifi_2 = {
        sopsFile = ../../secrets/home_wifi_2.env;
        restartUnits = [ "NetworkManager.service" ];
      };
      user_creds = {
        sopsFile = ../../secrets/user_creds.enc;
        format = "binary";
        neededForUsers = true;
      };
      ssh_private_key = {
        sopsFile = ../../secrets/ssh_private_key.enc;
        format = "binary";
        owner = "armand";
        path = "${home}/.ssh/id_ed25519";
        mode = "0600";
      };
      anthropic_key = userSecret "ANTHROPIC_API_KEY" // {
        sopsFile = ../../secrets/anthropic_key.enc;
        format = "binary";
      };
      cargo_registry_token = {
        sopsFile = ../../secrets/cargo_registry_token.enc;
        format = "binary";
        owner = "armand";
        mode = "0600";
        path = "${home}/.cargo/credentials.toml";
      };
      }
      // userSecretsFromYaml ../../secrets/app.yaml [
        "SPEECH_KEY"
        "SPEECH_REGION"
        "AZURE_OPENAI_KEY"
        "AZURE_OPENAI_ENDPOINT"
      ];
  };
}
