## Project overview

SignalNest is a focused SaaS app that enables founders and small product teams to collect, organize, and analyze customer feedback, linking it to individual customers and themes. The app facilitates collaboration within teams and includes essential billing functionalities.

## Target users

- Founders
- Small product teams

## Problem

Customer feedback is scattered across multiple sources, making it difficult for teams to keep track of what was requested, by whom, and to identify recurring themes or high-priority needs.

## Goals

- Make it easy to collect and organize customer feedback
- Link feedback to specific customers
- Enable collaborative discussion and organization of feedback within teams
- Provide insight into common requests and main themes
- Offer simple, reliable billing

## Core requirements

- User sign-up and authentication
- Workspace creation and management
- Invite and manage teammates within a workspace
- Add feedback items and associate them with customers
- Organize feedback using tags and user-defined themes
- Customer records management with basic contact info (name, email)
- Search and filter feedback
- Comment on feedback and mention teammates
- View main themes and see frequently requested items
- Billing functionality (Stripe integration) for paid accounts

## Key workflows

- Sign up and create a workspace
- Invite teammates to join the workspace
- Add new feedback, associating it with customers and organizing via tags/user-defined themes
- Search and filter through feedback records
- Comment on feedback, mentioning teammates for collaboration
- Track and display recurring feedback/themes (manually assigned by users)
- Manage workspace users and customer records (name, email)
- Upgrade/downgrade/cancel subscription and manage billing through Stripe

## Required for completion

- Stable user authentication and workspace onboarding
- Feedback submission/interface with customer association and tagging/user-defined themes
- Customer list and management tools with name and email
- Search and filtering functionality for feedback
- System for identifying and displaying recurring feedback/themes (user assignment)
- Team invitation, commenting, and mentioning capability
- Stripe-powered billing for paid accounts

## Deferred / later

- Dark mode
- Bulk actions on feedback
- Advanced analytics and reporting
- Custom/fancy dashboards
- Integrations with other platforms/services
- Enterprise-focused features

## Constraints and considerations

- Ruby on Rails (monolith), PostgreSQL, Hotwire/Stimulus, Tailwind CSS only
- Stripe for billing
- Deployed on Render
- Product should remain simple, polished, and focused in UX

## Completion and launch criteria

- Users can sign up, create a workspace, and invite teammates
- Users can add feedback, link it to customers (with name and email), and organize it with tags/user-defined themes
- Feedback can be searched and filtered
- Comments and team mentions work reliably within feedback
- Main feedback themes and frequent requests are clearly presented—using user-assigned themes
- Billing is operational; users can pay for their workspace
- App is functional and user-friendly for small teams

## Open questions

- How are main themes surfaced—do users define them, or does the app suggest them automatically?
