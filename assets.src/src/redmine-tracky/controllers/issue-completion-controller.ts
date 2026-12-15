import { Controller } from '@hotwired/stimulus'
import { CompletionResult } from '@interfaces/completion-result'
import ListController from '@controllers/list-controller'

// https://github.com/redmine/redmine/blob/467937a6ca2966da803ae5646fa228a7db08f440/app/assets/javascripts/application-legacy.js#L768-L799
declare function observeAutocompleteField(
  id: string,
  url: string,
  options: { select: Function },
): any

export default class extends Controller {
  declare readonly inputTarget: HTMLInputElement
  declare readonly listAnchorTarget: Element

  static targets = ['input', 'listAnchor']
  static values = { update: Boolean }

  private observedInput?: HTMLInputElement

  connect() {
    this.listenForInput()
    this.fetchIssuesFromURL()
  }

  private listenForInput() {
    this.cleanup()

    if (this.observedInput === this.inputTarget) return
    this.observedInput = this.inputTarget

    observeAutocompleteField(
      this.inputTarget.id,
      `${window.RedmineTracky.issueCompletionPath}?scope=all`,
      {
        select: (_event: Event, item: { item: CompletionResult }) => {
          this.addIssue(item)
          this.cleanup()
          return false
        },
      },
    )
  }

  private fetchIssuesFromURL() {
    const urlParams = new URLSearchParams(window.location.search)
    const issueIds = urlParams.getAll('issue_ids[]')

    issueIds.filter(v => v !== "").forEach((id) => {
      const url = window.RedmineTracky.issueCompletionPath
      const data = { term: id, scope: 'all' }

      $.get(url, data, null, 'json')
        .done((results: CompletionResult[]) => {
          const [result] = results
          this.addIssue({ item: result })
        })
        .fail(() => {
          console.error(`Failed to fetch issue with ID: ${id}`)
        })
    })
  }

  private addIssue(issue: { item: CompletionResult }) {
    const listController =
      this.application.getControllerForElementAndIdentifier(
        this.listAnchorTarget,
        'list',
      ) as ListController
    listController?.addItem(issue.item)
  }

  private clearInput() {
    $(this.inputTarget).val('')
  }

  private cleanup() {
    this.clearInput()
    $('.ui-autocomplete').hide()
    $('.ui-helper-hidden-accessible').hide()
  }
}
