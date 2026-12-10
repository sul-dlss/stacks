# frozen_string_literal: true

# Location codes mapped to the IP addresses in that location, read once at boot.
Rails.application.config.x.approved_locations = YAML.load_file(Rails.root.join(Settings.user.locations_file))
