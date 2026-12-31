# What Atty and its scripts may do in Home Assistant. Anything whose reply can contain a password,
# key or login token is left out: setup and options forms of integrations, which can show saved
# keys, backup settings and downloads, the error log, user logins, application credentials, signed
# links and Thread network keys. Check the reply in Home Assistant's source before you add to this.
# One exception cannot be separated: the state of a camera includes a token that shows only that
# camera's picture and changes every few minutes.
let
  host = "home.cb-tech.me";

  # Atty can see the garage doors but not move them. Moving includes adding them to an automation,
  # and giving them another name, area or label that is not listed here.
  # A template that joins pieces of a name is not recognized.
  garage = [
    "cover.garagesensors_*"
    "switch.garagesensors_*"
    "automation.tag_garage_door_*"
    "tag_scanned" # the tags on the wall start those automations
    "=outside" # the area and floor of the doors
    "=all"
    "5277f78b2dc92ebe16323ab0c26cbe15" # the device
    # Home Assistant also accepts these registry IDs in place of the names above.
    "aba98bfe0759baaafebbd728cebd47f0"
    "7177e403f07be3f9406d1a59b471e944"
    "5a041a39eb660eb1e1b1e86631b8c019"
    "838bedcfb02e989206e4621f71e5d810"
    "9851066f4c6d96ece9dc33331754c9b9"
    "5a2f1032abd545de6d0287cafc6f7f23"
  ];

  # Services that get around the rest of this file, called directly or from an automation.
  services = [
    # Understands "open the garage door".
    "=/api/services/conversation/process"
    "conversation.process"
    # Runs code in a browser where someone is signed in to Home Assistant.
    "=/api/services/browser_mod/javascript"
    "browser_mod.javascript"
    # Their errors can quote configuration.yaml.
    "=/api/services/homeassistant/check_config"
    "=/api/services/homeassistant/restart"
    "=/api/services/homeassistant/stop"
    "homeassistant.check_config"
    "homeassistant.restart"
    "homeassistant.stop"
  ];
  exclude_words = garage ++ services;

  configFiles = [
    "/api/config/automation/config/"
    "/api/config/scene/config/"
    "/api/config/script/config/"
  ];
in [
  {
    inherit host;
    methods = ["GET"];
    paths =
      configFiles
      ++ [
        "/api/calendars"
        "/api/camera_proxy/"
        "/api/config/config_entries/entry"
        "/api/config/config_entries/flow_handlers"
        "/api/events"
        "/api/history/"
        "/api/logbook"
        "/api/services"
        "/api/states"
      ];
  }
  {
    # Only this exact path, because others that start with it are not safe.
    inherit host;
    methods = ["GET"];
    paths = ["/api/config"];
    path_suffixes = ["/api/config"];
  }
  {
    inherit host;
    methods = ["POST"];
    paths = ["/api/template"];
  }
  {
    inherit host exclude_words;
    methods = ["POST"];
    paths =
      configFiles
      ++ [
        "/api/config/config_entries/entry/"
        "/api/events/"
        "/api/services/"
      ];
  }
  {
    inherit host;
    methods = ["DELETE"];
    paths = configFiles ++ ["/api/config/config_entries/entry/"];
  }
  {
    inherit host;
    methods = ["GET"];
    paths = ["/api/websocket"];
    websocket_types = [
      "application_credentials/config"
      "application_credentials/config_entry"
      "assist_pipeline/device/list"
      "assist_pipeline/language/list"
      "blueprint/list"
      "config/auth/list"
      "config/device_registry/list*"
      "config/entity_registry/get*"
      "config/entity_registry/list*"
      "config/entity_registry/settings/get"
      "config_entries/flow/progress"
      "config_entries/get"
      "config_entries/get_single"
      "config_entries/subentries/list"
      "diagnostics/get"
      "diagnostics/list"
      "energy/get_prefs"
      "energy/info"
      "energy/solar_forecast"
      "energy/validate"
      "get_config"
      "get_services"
      "get_states"
      "homeassistant/expose_entity/list"
      "lovelace/config"
      "manifest/list"
      "marketplace/critical/list"
      "marketplace/info"
      "marketplace/repositories/list"
      "marketplace/repositories/removed"
      "marketplace/repository/info"
      "marketplace/repository/releases"
      "media_source/browse_media"
      "media_source/search_media"
      "network"
      "network/url"
      "persistent_notification/get"
      "ping"
      "recorder/get_statistics_metadata"
      "recorder/statistic_during_period"
      "recorder/statistics_during_period"
      "recorder/validate_statistics"
      "repairs/get_issue_data"
      "repairs/list_issues"
      "search/related"
      "thread/list_datasets"
      "trace/get"
      "trace/list"
    ];
  }
  {
    inherit host exclude_words;
    methods = ["GET"];
    paths = ["/api/websocket"];
    websocket_types = [
      "assist_pipeline/pipeline/*"
      "assist_pipeline/pipeline_debug/*"
      "blueprint/delete"
      "blueprint/import"
      "blueprint/save"
      "calendar/event/*"
      "config/area_registry/*"
      "config/category_registry/*"
      "config/core/detect"
      "config/core/update"
      "config/device_registry/*"
      "config/entity_registry/*"
      "config/floor_registry/*"
      "config/label_registry/*"
      "config_entries/disable"
      "config_entries/subentries/delete"
      "config_entries/subentries/update"
      "config_entries/update"
      "counter/*"
      "energy/save_prefs"
      "homeassistant/expose_entity"
      "homeassistant/expose_new_entities/*"
      "input_boolean/*"
      "input_button/*"
      "input_datetime/*"
      "input_number/*"
      "input_select/*"
      "input_text/*"
      "lovelace/dashboards/*"
      "person/*"
      "recorder/adjust_sum_statistics"
      "recorder/clear_statistics"
      "recorder/update_statistics_issues"
      "recorder/update_statistics_metadata"
      "repairs/ignore_issue"
      "schedule/*"
      "timer/*"
      "todo/item/*"
      "zone/*"
    ];
  }
  {
    # A dashboard may show the garage doors, because only a person can press its buttons.
    inherit host;
    methods = ["GET"];
    paths = ["/api/websocket"];
    websocket_types = ["lovelace/config/save"];
    exclude_words = services;
  }
]
