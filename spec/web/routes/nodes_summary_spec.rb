require_relative '../../spec_helper'

describe Oxidized::API::WebApp do
  include Rack::Test::Methods

  def app
    Oxidized::API::WebApp
  end

  before do
    # Sinatra merges a Hash into an existing Hash setting: reset the key explicitly
    app.set(:configuration, { summary_up_to_date_days: nil })

    t = Time.now.utc
    stats = mock('Oxidized::Node::Stats')
    stats.stubs(:get).returns({ success: [{ end: t - 3600, time: 2.0 }], timeout: [{ end: t - 60, time: 4.0 }] })
    last = Struct.new(:start, :end, :status, :time).new(t - 64, t - 60, :timeout, 4.0)
    node = mock('Oxidized::Node')
    node.stubs(:name).returns('sw<1>')
    node.stubs(:group).returns('hpe/aruba-6100')
    node.stubs(:model).returns(Object.new)
    node.stubs(:last).returns(last)
    node.stubs(:stats).returns(stats)
    node.stubs(:err_type).returns('Timeout::Error')
    node.stubs(:err_reason).returns('<script>alert(1)</script>')
    # Oxidized::Nodes is an Array of nodes
    app.set(:nodes, [node])
  end

  describe 'get /nodes/summary' do
    it 'shows the summary in the html view' do
      get '/nodes/summary'

      _(last_response.ok?).must_equal true
      body = last_response.body
      _(body).must_include 'id="summaryCards"'
      _(body).must_match(%r{id="summaryTotal">1</div>})
      _(body).must_match(%r{id="summaryUpToDate">1</div>})
      _(body).must_match(%r{id="summaryFailing">1</div>})
      _(body).must_include 'Up to date (&lt; 8 days)'
      _(body).must_include 'sw&lt;1&gt;'
      _(body).wont_include '<script>alert(1)</script>'
      _(body).must_include 'Timeout::Error'
    end

    it 'shows the status when the node has no error' do
      node = app.settings.nodes.first
      node.stubs(:err_type).returns(nil)
      get '/nodes/summary'

      _(last_response.body).must_match(%r{<td title="[^"]*">timeout</td>})
    end

    it 'returns the summary as json' do
      get '/nodes/summary.json'

      _(last_response.ok?).must_equal true
      _(last_response.content_type).must_include 'application/json'
      data = JSON.parse(last_response.body)
      _(data['total']).must_equal 1
      _(data['failing']).must_equal 1
      _(data['by_group']['hpe/aruba-6100']['failing']).must_equal 1
      _(data['failing_nodes'][0]['name']).must_equal 'sw<1>'
    end

    it 'uses summary_up_to_date_days from the configuration' do
      app.set(:configuration, { summary_up_to_date_days: 30 })
      get '/nodes/summary.json'

      _(JSON.parse(last_response.body)['up_to_date_days']).must_equal 30
    end
  end
end
