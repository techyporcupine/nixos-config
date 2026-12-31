# What Atty and its scripts may do in Home Assistant. Anything whose reply can contain a password,
# key or login token is left out: setup and options forms of integrations, which can show saved
# keys, backup settings and downloads, the error log, user logins, application credentials, signed
# links and Thread network keys. Check the reply in Home Assistant's source before you add to this.
# One exception cannot be separated: the state of a camera includes a token that shows only that
# camera's picture and changes every few minutes.
let
  host = "home.cb-tech.me";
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
    paths =
      configFiles
      ++ [
        "/api/config/config_entries/entry/"
        "/api/config/core/check_config"
        "/api/events/"
        "/api/services/"
        "/api/states/"
        "/api/template"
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
      "assist_pipeline/pipeline/*"
      "assist_pipeline/pipeline_debug/*"
      "backup/agents/info"
      "backup/delete"
      "backup/details"
      "backup/generate"
      "backup/info"
      "blueprint/delete"
      "blueprint/import"
      "blueprint/list"
      "blueprint/save"
      "calendar/event/*"
      "call_service"
      "config/area_registry/*"
      "config/auth/list"
      "config/category_registry/*"
      "config/core/detect"
      "config/core/update"
      "config/device_registry/*"
      "config/entity_registry/*"
      "config/floor_registry/*"
      "config/label_registry/*"
      "config_entries/disable"
      "config_entries/flow/progress"
      "config_entries/get"
      "config_entries/get_single"
      "config_entries/subentries/delete"
      "config_entries/subentries/list"
      "config_entries/subentries/update"
      "config_entries/update"
      "counter/*"
      "diagnostics/get"
      "diagnostics/list"
      "energy/get_prefs"
      "energy/info"
      "energy/save_prefs"
      "energy/solar_forecast"
      "energy/validate"
      "get_config"
      "get_services"
      "get_states"
      "homeassistant/expose_entity"
      "homeassistant/expose_entity/list"
      "homeassistant/expose_new_entities/*"
      "input_boolean/*"
      "input_button/*"
      "input_datetime/*"
      "input_number/*"
      "input_select/*"
      "input_text/*"
      "lovelace/config"
      "lovelace/config/save"
      "lovelace/dashboards/*"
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
      "person/*"
      "ping"
      "recorder/adjust_sum_statistics"
      "recorder/clear_statistics"
      "recorder/get_statistics_metadata"
      "recorder/statistic_during_period"
      "recorder/statistics_during_period"
      "recorder/update_statistics_issues"
      "recorder/update_statistics_metadata"
      "recorder/validate_statistics"
      "repairs/get_issue_data"
      "repairs/ignore_issue"
      "repairs/list_issues"
      "schedule/*"
      "search/related"
      "thread/list_datasets"
      "timer/*"
      "todo/item/*"
      "trace/get"
      "trace/list"
      "zone/*"
    ];
  }
]
