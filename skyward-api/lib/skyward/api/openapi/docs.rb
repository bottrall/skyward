# frozen_string_literal: true

require 'cgi/escape'
require 'json'

module Skyward::API::OpenAPI::Docs
  extend self

  PATH = '/docs' #: String

  HTML_TYPE = 'text/html; charset=utf-8' #: String

  SCALAR_URL = 'https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.75.1/dist/browser/standalone.js' #: String

  SCALAR_INTEGRITY = 'sha384-G+2Q2i9l3PPfmYkk0b4BAIUrs7xb/DNaTL1wCYYab4c9dIKlCyiqzC0Qx3eq9Wf6' #: String

  SELECT_CSS = <<~CSS #: String
    @supports (appearance: base-select) {
      .scalar-app select:not([multiple]),
      .scalar-app select:not([multiple])::picker(select) {
        appearance: base-select;
      }

      .scalar-app select:not([multiple]) {
        padding-inline-end: 24px;
        color: var(--scalar-color-1);
        font-family: var(--scalar-font);
        font-size: var(--scalar-small);
      }

      .scalar-app select:not([multiple])::picker-icon {
        color: var(--scalar-color-2);
        transition: 0.2s rotate;
      }

      .scalar-app select:not([multiple]):open::picker-icon {
        rotate: 180deg;
      }

      .scalar-app select:not([multiple])::picker(select) {
        width: anchor-size(width);
        padding: 4px;
        border: 1px solid var(--scalar-border-color);
        border-radius: var(--scalar-radius);
        background: var(--scalar-background-1);
        color: var(--scalar-color-1);
      }

      .scalar-app select:not([multiple]) option {
        padding: 8px 12px;
        border-radius: var(--scalar-radius);
        cursor: pointer;
      }

      .scalar-app select:not([multiple]) option:hover,
      .scalar-app select:not([multiple]) option:focus-visible {
        background: var(--scalar-background-2);
      }

      .scalar-app select:not([multiple]) option:checked {
        background: var(--scalar-background-accent);
        font-weight: var(--scalar-semibold);
      }

      .scalar-app select:not([multiple]) option::checkmark {
        order: 1;
        margin-left: auto;
        color: var(--scalar-color-accent);
      }
    }
  CSS

  # @rbs title: String
  # @rbs scalar_url: String
  # @rbs return: String
  def page(title:, scalar_url:)
    integrity = %( integrity="#{SCALAR_INTEGRITY}" crossorigin="anonymous") if scalar_url == SCALAR_URL
    configuration = JSON.generate(withDefaultFonts: false, customCss: SELECT_CSS)
    <<~HTML.freeze
      <!doctype html>
      <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>#{CGI.escapeHTML(title)}</title>
        </head>
        <body>
          <script id="api-reference" data-url="openapi.json" data-configuration="#{CGI.escapeHTML(configuration)}"></script>
          <script src="#{CGI.escapeHTML(scalar_url)}"#{integrity}></script>
        </body>
      </html>
    HTML
  end
end
