{ pkgs, ... }:
{
  programs.yazi = {
    enable = true;
    enableNushellIntegration = false;
    plugins = {
      glow = pkgs.yaziPlugins.glow;
      # prepend_previewers = [
      #   {
      #     mime = "text/markdown";
      #     run = "glow";
      #   }
      #   {
      #     url = "*.md";
      #     run = "glow";
      #   }
      # ];
    };
    settings = {
      opener = {
        edit = [
          {
            run = "hx %s";
            block = true;
          }
        ];
        text = [
          {
            run = "hx %s";
            block = true;
          }
        ];
        image = [
          {
            run = "swayimg %s";
            orphan = true;
          }
        ];
        video = [
          {
            run = "vlc %s";
            orphan = true;
          }
        ];
        pdf = [
          {
            run = "zathura %s";
            orphan = true;
          }
        ];
        audio = [
          {
            run = "vlc %s";
            orphan = true;
          }
        ];
      };

      open = {
        prepend_rules = [
          {
            url = "*.jsx";
            use = "edit";
          }
          {
            url = "*.json";
            use = "edit";
          }
          {
            url = "*.md";
            use = "edit";
          }
          {
            url = "*.js";
            use = "edit";
          }
          {
            url = "*.ts";
            use = "edit";
          }
          {
            url = "*.tsx";
            use = "edit";
          }
          {
            url = "*.php";
            use = "edit";
          }
          {
            mime = "application/json";
            use = "edit";
          }
          {
            mime = "application/javascript";
            use = "edit";
          }
          {
            mime = "application/typescript";
            use = "edit";
          }
          {
            mime = "application/xml";
            use = "edit";
          }
          
          {
            mime = "text/*";
            use = "edit";
          }
          {
            mime = "image/*";
            use = "image";
          }
          {
            mime = "video/*";
            use = "video";
          }
          {
            mime = "application/pdf";
            use = "pdf";
          }
          {
            mime = "audio/*";
            use = "audio";
          }
        ];
      };
    };
  };
}
