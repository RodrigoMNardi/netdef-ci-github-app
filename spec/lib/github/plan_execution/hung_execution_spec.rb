#  SPDX-License-Identifier: BSD-2-Clause
#
#  hung_execution_spec.rb
#  Part of NetDEF CI System
#
#  Copyright (c) 2026 by
#  Network Device Education Foundation, Inc. ("NetDEF")
#
#  frozen_string_literal: true

describe Github::PlanExecution::HungExecution do
  let(:check_suite) { create(:check_suite, bamboo_ci_ref: 'FRR-PULLREQ3-25977') }
  let(:ref) { check_suite.bamboo_ci_ref }
  let(:delayed) { double('delayed CancelHungExecution', cancel: true, verify: true) }

  before do
    allow(CancelHungExecution).to receive(:delay).and_return(delayed)
    allow(BambooCi::StopPlan).to receive(:stop_execution).and_return(true)
    allow(described_class).to receive(:add_comment_to_ci)
  end

  def handler(method)
    "--- !ruby/object:Delayed::PerformableMethod\nobject: !ruby/class 'CancelHungExecution'\n" \
      "method_name: :#{method}\nargs:\n- #{check_suite.id}\n- 1\n"
  end

  describe '.cancel_later' do
    it 'enqueues the first stop' do
      described_class.cancel_later(check_suite)

      expect(CancelHungExecution).to have_received(:delay).with(queue: described_class::QUEUE)
      expect(delayed).to have_received(:cancel).with(check_suite.id, 1)
    end

    it 'does nothing without a Bamboo execution' do
      check_suite.update(bamboo_ci_ref: nil)

      described_class.cancel_later(check_suite)

      expect(CancelHungExecution).not_to have_received(:delay)
    end

    %i[cancel verify].each do |method|
      it "does not start a second chain while a #{method} is pending" do
        Delayed::Job.create!(queue: described_class::QUEUE, handler: handler(method))

        described_class.cancel_later(check_suite)

        expect(CancelHungExecution).not_to have_received(:delay)
      end
    end

    it 'starts a new chain when the previous one failed for good' do
      Delayed::Job.create!(queue: described_class::QUEUE, handler: handler(:verify), failed_at: Time.now)

      described_class.cancel_later(check_suite)

      expect(delayed).to have_received(:cancel).with(check_suite.id, 1)
    end
  end

  describe '.cancel' do
    context 'when Bamboo still runs the execution' do
      before { allow(BambooCi::Result).to receive(:active?).with(ref).and_return(true) }

      it 'sends the ci:rerun stop and checks again a few minutes later' do
        freeze = Time.now
        allow(Time).to receive(:now).and_return(freeze)

        described_class.cancel(check_suite.id, 1)

        expect(BambooCi::StopPlan).to have_received(:stop_execution).with(ref)
        expect(CancelHungExecution).to have_received(:delay)
          .with(run_at: 5.minutes.from_now.utc, queue: described_class::QUEUE)
        expect(delayed).to have_received(:verify).with(check_suite.id, 1)
      end

      it 'waits 30 minutes after the second stop' do
        freeze = Time.now
        allow(Time).to receive(:now).and_return(freeze)

        described_class.cancel(check_suite.id, 2)

        expect(CancelHungExecution).to have_received(:delay)
          .with(run_at: 30.minutes.from_now.utc, queue: described_class::QUEUE)
      end

      it 'logs a stop Bamboo refused and still checks it' do
        allow(BambooCi::StopPlan).to receive(:stop_execution).and_return(false)

        described_class.cancel(check_suite.id, 1)

        expect(delayed).to have_received(:verify).with(check_suite.id, 1)
      end
    end

    context 'when Bamboo no longer runs the execution' do
      before { allow(BambooCi::Result).to receive(:active?).with(ref).and_return(false) }

      it 'does not send a stop' do
        described_class.cancel(check_suite.id, 1)

        expect(BambooCi::StopPlan).not_to have_received(:stop_execution)
        expect(CancelHungExecution).not_to have_received(:delay)
      end
    end

    it 'ignores a deleted execution' do
      described_class.cancel(0, 1)

      expect(BambooCi::StopPlan).not_to have_received(:stop_execution)
    end
  end

  describe '.verify' do
    context 'when the execution stopped' do
      before { allow(BambooCi::Result).to receive(:active?).with(ref).and_return(false) }

      it 'ends the chain' do
        described_class.verify(check_suite.id, 1)

        expect(BambooCi::StopPlan).not_to have_received(:stop_execution)
        expect(described_class).not_to have_received(:add_comment_to_ci)
      end
    end

    context 'when the execution is still running' do
      before { allow(BambooCi::Result).to receive(:active?).with(ref).and_return(true) }

      it 'sends the next stop' do
        described_class.verify(check_suite.id, 1)

        expect(BambooCi::StopPlan).to have_received(:stop_execution).with(ref)
        expect(delayed).to have_received(:verify).with(check_suite.id, 2)
      end

      it 'comments in Bamboo after the last stop' do
        described_class.verify(check_suite.id, described_class::MAX_ATTEMPTS)

        expect(BambooCi::StopPlan).not_to have_received(:stop_execution)
        expect(described_class).to have_received(:add_comment_to_ci).with(ref, /tried to cancel it 3 times/)
      end
    end

    it 'ignores a deleted execution' do
      described_class.verify(0, 1)

      expect(described_class).not_to have_received(:add_comment_to_ci)
    end
  end
end
