require_relative '../../spec_helper'

SummarySpecIOS = Class.new
SummarySpecAOSCX = Class.new
SummarySpecNode = Struct.new(:name, :group, :model, :last, :stats, :err_type, :err_reason, :auth_index)
SummarySpecRun = Struct.new(:start, :end, :status, :time)

describe Oxidized::API::Helpers::Summary do
  let(:helper) { Class.new { include Oxidized::API::Helpers::Summary }.new }
  let(:now) { Time.utc(2026, 12, 8, 12, 0, 0) }

  def stats(history)
    s = mock('Oxidized::Node::Stats')
    s.stubs(:get).returns(history)
    s
  end

  def summary(nodes, days = 8)
    helper.send(:nodes_summary, nodes, days, now)
  end

  def day(count)
    count * 86_400
  end

  before do
    @ok = SummarySpecNode.new(
      'sw1', 'hpe/aruba-6100', SummarySpecAOSCX.new, SummarySpecRun.new(now - day(1), now - day(1) + 5, :success, 5.0),
      stats({ success: [{ end: now - day(1) + 5, time: 5.0 }], counter: { success: 1 } }), nil, nil, 0
    )
    @old = SummarySpecNode.new(
      'sw2', 'hpe/aruba-6100', SummarySpecAOSCX.new, SummarySpecRun.new(now - day(10), now - day(10), :success, 3.0),
      stats({ success: [{ end: now - day(10), time: 3.0 }] }), nil, nil, 1
    )
    @ko = SummarySpecNode.new(
      'sw3', 'cisco/c9300', SummarySpecIOS.new, SummarySpecRun.new(now - 60, now - 30, :no_connection, 30.0),
      stats({ success: [{ end: now - day(3), time: 4.0 }], no_connection: [{ end: now - 30, time: 30.0 }] }),
      'Net::SSH::AuthenticationFailed', 'Authentication failed for user backup', 0
    )
    @new = SummarySpecNode.new('sw4', nil, SummarySpecIOS.new, nil, stats({}), nil, nil, nil)
  end

  it 'counts up-to-date, outdated, never backed up and failing nodes' do
    s = summary([@ok, @old, @ko, @new])

    _(s[:total]).must_equal 4
    _(s[:up_to_date]).must_equal 2
    _(s[:outdated]).must_equal 1
    _(s[:never]).must_equal 1
    _(s[:failing]).must_equal 1
    _(s[:last_run]).must_equal now - 30
    _(s[:avg_time]).must_equal 10.5
  end

  it 'uses the up-to-date limit in days' do
    _(summary([@ok, @old], 30)[:up_to_date]).must_equal 2
  end

  it 'counts nodes by group and by model' do
    s = summary([@ok, @old, @ko, @new])

    _(s[:by_group]['hpe/aruba-6100']).must_equal({ total: 2, up_to_date: 1, failing: 0 })
    _(s[:by_group]['cisco/c9300']).must_equal({ total: 1, up_to_date: 1, failing: 1 })
    _(s[:by_group]['default']).must_equal({ total: 1, up_to_date: 0, failing: 0 })
    _(s[:by_model].keys).must_equal %w[SummarySpecAOSCX SummarySpecIOS]
  end

  it 'lists failing nodes with their last error' do
    f = summary([@ok, @ko])[:failing_nodes]

    _(f.size).must_equal 1
    _(f[0][:name]).must_equal 'sw3'
    _(f[0][:last_status]).must_equal 'no_connection'
    _(f[0][:last_success]).must_equal now - day(3)
    _(f[0][:err_type]).must_equal 'Net::SSH::AuthenticationFailed'
  end

  it 'lists the most recent failures first' do
    @old.stats = stats({ timeout: [{ end: now - day(2), time: 9.0 }] })
    f = summary([@old, @ko])[:recent_failures]

    _(f.map { |x| x[:name] }).must_equal %w[sw3 sw2]
    _(f[1][:status]).must_equal 'timeout'
  end

  it 'lists nodes that logged in with later credentials' do
    l = summary([@ok, @old, @ko, @new])[:later_credentials]

    _(l.map { |x| x[:name] }).must_equal ['sw2']
    _(l[0][:auth_index]).must_equal 1
  end

  it 'works with nodes that do not report the credentials used' do
    plain = Struct.new(:name, :group, :model, :last, :stats, :err_type, :err_reason)
                  .new('sw5', 'g', SummarySpecIOS.new, nil, stats({}), nil, nil)
    _(summary([plain])[:later_credentials]).must_equal []
  end
end
