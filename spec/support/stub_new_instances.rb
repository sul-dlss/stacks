# frozen_string_literal: true

##
# Spec helper module for stubbing methods on the instances of a class that are
# created (via .new) during an example, e.g. the controller handling a request.
module StubNewInstances
  def stub_new_instances(klass, **messages)
    allow(klass).to receive(:new).and_wrap_original do |original, *args, **kwargs, &block|
      original.call(*args, **kwargs, &block).tap do |instance|
        allow(instance).to receive_messages(messages)
      end
    end
  end
end

RSpec.configure do |config|
  config.include StubNewInstances
end
