#  SPDX-License-Identifier: BSD-2-Clause
#
#  cancel_hung_execution_spec.rb
#  Part of NetDEF CI System
#
#  Copyright (c) 2026 by
#  Network Device Education Foundation, Inc. ("NetDEF")
#
#  frozen_string_literal: true

describe CancelHungExecution do
  it 'delegates the stop to Github::PlanExecution::HungExecution' do
    allow(Github::PlanExecution::HungExecution).to receive(:cancel)

    described_class.cancel(42, 1)

    expect(Github::PlanExecution::HungExecution).to have_received(:cancel).with(42, 1)
  end

  it 'delegates the check to Github::PlanExecution::HungExecution' do
    allow(Github::PlanExecution::HungExecution).to receive(:verify)

    described_class.verify(42, 2)

    expect(Github::PlanExecution::HungExecution).to have_received(:verify).with(42, 2)
  end
end
