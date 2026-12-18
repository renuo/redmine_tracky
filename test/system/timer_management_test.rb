# frozen_string_literal: true

require File.expand_path('../application_system_test_case', __dir__)

SimpleCov.command_name 'test:system'

class TimerManagementTest < ApplicationSystemTestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :issue_statuses, :issues,
           :enumerations, :custom_fields, :custom_values, :custom_fields_trackers,
           :watchers, :journals, :journal_details, :versions,
           :workflows, :wikis, :wiki_pages, :wiki_contents, :wiki_content_versions

  setup do
    login_user('admin', 'admin')
    User.current = User.find(1)
    # User.current.preference.update(time_zone: 'Tijuana')
    visit timer_sessions_path
  end

  test 'creation of timer' do
    find('[data-name="timer-start"]').click
    assert has_content?(I18n.t('timer_sessions.timer.stop'))
    assert has_content?(I18n.t('timer_sessions.timer.cancel'))
  end

  test 'cancelation of timer' do
    FactoryBot.create(:timer_session, finished: false, user: User.current)
    visit timer_sessions_path
    assert has_content?(I18n.t('timer_sessions.index.title'))
    find('[data-name="timer-cancel"]', wait: 5).click
    page.driver.browser.switch_to.alert.accept
    assert has_content?(I18n.t('timer_sessions.timer.start'))
  end

  test 'update running timer' do
    timer_session = FactoryBot.create(:timer_session, finished: false, user: User.current)
    visit timer_sessions_path
    assert has_content?(I18n.t('timer_sessions.index.title'))
    fill_in 'timer_session_comments', with: 'Working on stuff'
    assert timer_session.comments, 'Working on stuff'
  end

  test 'stopping of timer with invalid attributes' do
    FactoryBot.create(:timer_session, finished: false, user: User.current)
    visit timer_sessions_path
    assert has_content?(I18n.t('timer_sessions.index.title'))
    find('[data-name="timer-stop"]').click
    assert has_content?(I18n.t('activerecord.errors.models.timer_session.attributes.issue_id.no_selection',
                               locale: :en))
  end

  test 'starting of timer with invalid attributes and present issues' do
    time_in_user_time_zone = User.current.convert_time_to_user_timezone(Time.zone.now)

    fill_in 'timer_session[issue_id]', with: Issue.first.subject
    select_issue_suggestion('timer_session_issue_id', Issue.first)

    fill_in 'timer_session[issue_id]', with: Issue.second.subject
    select_issue_suggestion('timer_session_issue_id', Issue.second)

    fill_in 'timer_session_timer_start',
            with: time_in_user_time_zone.strftime(I18n.t('timer_sessions.formats.datetime_format'))
    fill_in 'timer_session_timer_end',
            with: time_in_user_time_zone.strftime(I18n.t('timer_sessions.formats.datetime_format'))

    subjects = [Issue.first.subject, Issue.second.subject]
    find('[data-name="timer-start"]').click
    assert has_content?(subjects[0])
    assert has_content?(subjects[1])
  end

  test 'stopping timer with valid attributes' do
    timer_session = FactoryBot.create(:timer_session, :with_issues, finished: false, user: User.current)
    timer_session.reload

    visit timer_sessions_path
    assert has_content?(I18n.t('timer_sessions.index.title'))
    assert_not TimerSession.last.finished?

    find('[data-name="timer-stop"]', wait: 5).click
    assert has_content?(timer_session.comments, wait: 5)
    assert TimerSession.last.finished?
  end

  test 'stopping timer with correction' do
    timer_session = FactoryBot.create(:timer_session, finished: false, user: User.current, timer_end: nil)
    TimerSessionIssue.create!(
      issue_id: Issue.find(1).id,
      timer_session_id: timer_session.id
    )
    visit timer_sessions_path
    assert_nil TimerSession.last.timer_end
    datetime_format = I18n.t('timer_sessions.formats.datetime_format')
    corrected_end = User.current.convert_time_to_user_timezone(30.minutes.ago).strftime(datetime_format)

    # Focusing the empty field makes flatpickr prefill it with the current time, which typing would append to
    find('#timer_session_timer_end').click
    fill_in 'timer_session_timer_end', with: corrected_end
    find('[data-name="timer-stop"]').click
    assert has_content?(timer_session.comments)
    assert_equal corrected_end, TimerSession.last.timer_end.strftime(datetime_format)
  end

  test 'prefills end with start when timer was started before today' do
    FactoryBot.create(:timer_session, finished: false, user: User.current, timer_start: 2.days.ago, timer_end: nil)
    visit timer_sessions_path

    timer_start = find('#timer_session_timer_start').value
    assert_predicate timer_start, :present?

    find('#timer_session_timer_end').click
    assert_field 'timer_session_timer_end', with: timer_start
  end

  test 'prefills end with current time when timer was started today' do
    FactoryBot.create(:timer_session, finished: false, user: User.current, timer_start: 1.minute.ago, timer_end: nil)
    visit timer_sessions_path

    find('#timer_session_timer_end').click
    browser_today = evaluate_script(<<~JS)
      new Date().toLocaleDateString('de-CH', { day: '2-digit', month: '2-digit', year: 'numeric' })
    JS
    assert_field 'timer_session_timer_end', with: /\A#{browser_today} /
  end

  test 'shows the elapsed time of a running timer' do
    User.current.preference.update!(time_zone: 'Europe/Zurich')
    # Sessions store the user's wall-clock time without zone, as SessionCreator does with asctime
    timer_start = User.current.convert_time_to_user_timezone(90.minutes.ago).asctime
    FactoryBot.create(:timer_session, finished: false, user: User.current, timer_start:, timer_end: nil)
    visit timer_sessions_path

    assert_selector '#hours-clock', text: /\A01:3[01]:\d\d\z/
  end

  test 'sets the end from a number of hours after the start' do
    FactoryBot.create(:timer_session, finished: false, user: User.current, timer_start: 3.hours.ago, timer_end: nil)
    visit timer_sessions_path
    datetime_format = I18n.t('timer_sessions.formats.datetime_format')
    timer_start = Time.strptime(find('#timer_session_timer_start').value, datetime_format)

    fill_in 'timer_session_absolute_time', with: '1.5'
    find('#timer_session_absolute_time').send_keys(:tab)

    assert_field 'timer_session_timer_end', with: (timer_start + 90.minutes).strftime(datetime_format)
    assert_field 'timer_session_absolute_time', with: ''
  end

  test 'loading timer with issues from url' do
    visit timer_sessions_path(issue_ids: [Issue.first.id, Issue.second.id])

    assert_text Issue.first.subject
    assert_text Issue.second.subject
  end

  test 'loading timer with issues from url shows markup in subject and project name as text' do
    issue = Issue.first
    issue.update_column(:subject, '<img src="x" onerror="window.trackyXss = true">')
    issue.project.update_column(:name, '<b>Evil</b> project')

    visit timer_sessions_path(issue_ids: [issue.id])

    assert_text '<img src="x" onerror="window.trackyXss = true">'
    assert_text "<b>Evil</b> project - #{issue.id}:"
    assert_nil evaluate_script('window.trackyXss')
  end

  test 'loading timer with empty issues from url' do
    visit timer_sessions_path(issue_ids: [])

    assert_no_text Issue.first.subject
    assert_no_text Issue.second.subject
  end

  test 'preserves filter parameters when stopping a timer' do
    filter_date = 1.week.ago.strftime('%Y-%m-%d')
    current_date = Date.today.strftime('%Y-%m-%d')

    visit timer_sessions_path(filter: { min_date: filter_date, max_date: current_date })

    assert_equal filter_date, find('input[name="filter[min_date]"]').value
    assert_equal current_date, find('input[name="filter[max_date]"]').value

    find('[data-name="timer-start"]').click
    assert has_content?(I18n.t('timer_sessions.timer.stop'))

    fill_in 'timer_session[issue_id]', with: Issue.first.subject
    select_issue_suggestion('timer_session_issue_id', Issue.first)

    find('[data-name="timer-stop"]', wait: 5).click

    assert_equal filter_date, find('input[name="filter[min_date]"]').value
    assert_equal current_date, find('input[name="filter[max_date]"]').value
  end

  test 'preserves filter parameters when canceling a timer' do
    filter_date = 1.week.ago.strftime('%Y-%m-%d')
    current_date = Date.today.strftime('%Y-%m-%d')

    visit timer_sessions_path(filter: { min_date: filter_date, max_date: current_date })

    assert_equal filter_date, find('input[name="filter[min_date]"]').value
    assert_equal current_date, find('input[name="filter[max_date]"]').value

    find('[data-name="timer-start"]').click
    assert has_content?(I18n.t('timer_sessions.timer.cancel'))

    find('[data-name="timer-cancel"]', wait: 5).click
    page.driver.browser.switch_to.alert.accept

    assert_equal filter_date, find('input[name="filter[min_date]"]').value
    assert_equal current_date, find('input[name="filter[max_date]"]').value
  end

  test 'timezone warning is hidden when account timezone matches browser timezone' do
    User.current.preference.update!(time_zone: 'Europe/Zurich')

    visit timer_sessions_path

    assert_selector '[data-tracky--timer-target="timezoneWarning"]', visible: false
  end

  test 'timezone warning is shown when account timezone differs from browser timezone' do
    User.current.preference.update!(time_zone: 'UTC')

    visit timer_sessions_path

    assert_selector '[data-tracky--timer-target="timezoneWarning"]', visible: true
  end
end
