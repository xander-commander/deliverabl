require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "builder preview presents deliverabl as a no-code app builder without replacing home" do
    get builder_preview_url

    assert_response :success
    assert_select "title", text: "deliverabl — The no-prompt no-code app builder"
    assert_select "main.builder-preview"
    assert_select "main.builder-preview > section", minimum: 16
    assert_select "h1", text: /From idea to done.*Nothing in the way/m
    assert_select "body", text: /A no-code, no-prompt app builder/i
    assert_select ".studio-kicker em.underline", text: "app builder."
    assert_select "main.builder-preview", text: /No code\..*No prompts\..*Describe what you want, and Deliverabl builds it\..*The premier prototyping software on the web\./m
    assert_select ".studio-hero span.-rotate-1.bg-\\[\\#3157E7\\]", text: "No prompts."
    assert_select ".studio-hero span.text-4xl.sm\\:text-6xl", text: "No code."
    assert_select "[data-testid='tracker-build-callout']", text: /Sit back and track the project while it’s being built\./
    assert_select "[data-testid='tracker-build-callout'].grid"
    assert_select "[data-testid='tracker-build-callout'] p.text-xl.sm\\:text-2xl.lg\\:text-3xl"
    assert_select "[data-testid='tracker-build-callout'].mt-16.sm\\:mt-20"
    assert_select "[data-testid='tracker-build-callout'] svg.h-40.w-full.sm\\:h-52.lg\\:h-64"
    assert_select "[data-testid='tracker-build-callout'] svg path", count: 3
    assert_select "section[aria-labelledby='builder-process-heading']", text: /Complete the app brief once.*No prompting.*Sit back and watch it happen/m
    assert_select "section[aria-labelledby='not-chat-heading']", text: /No-code was step one.*No-prompt is next.*Fill it out.*Then sit back.*No repeated prompts/m
    assert_select "section[aria-labelledby='builder-for-heading']", text: /Startup founders.*SaaS builders.*Operators.*Agencies.*studios/m
    assert_select "section[aria-labelledby='build-types-heading']", text: /Working prototypes.*Ready to prove the idea.*More than a throwaway mockup/m
    assert_select "section[aria-labelledby='build-types-heading']", text: /Prototypes.*MVPs.*SaaS products.*AI applications.*Websites.*web apps.*Customer portals.*Marketplaces.*Internal tools.*Membership products/m
    assert_select "section[aria-labelledby='build-types-heading'] article", count: 8
    assert_select "section[aria-labelledby='starting-point-heading']", text: /rough idea.*Screenshots.*spreadsheet.*old app/mi
    assert_select "section[aria-labelledby='design-heading']", text: /No generic chat window.*No samey dashboard kit/m
    assert_select "section[aria-labelledby='design-heading'] span", text: "Start the main workflow →"
    assert_select "section[aria-labelledby='design-heading'] div.h-12", count: 0
    assert_select "section[aria-labelledby='connections-heading']", text: /Payments.*Email.*Data.*Hosting/m
    assert_select "section[aria-label='Milestone progress tracker']", text: /Deliverabl is moving your project forward/m
    assert_select "section[aria-labelledby='status-heading']", text: /window into the automated build.*not a client portal/m
    assert_select "section[aria-labelledby='ownership-heading']", text: /You own the code.*You choose what happens next.*keep coding.*freelancer.*engineering team.*continue building with Deliverabl.*repository.*accounts.*data/mi
    assert_select "section[aria-labelledby='ownership-heading'] li", count: 3
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /Bubble.*Glide.*Softr.*Lovable.*Replit.*Bolt\.new.*Base44.*FlutterFlow.*Deliverabl/m
    assert_select "section[aria-labelledby='builder-comparison-heading'] table caption", text: "Comparison of Bubble, Glide, Softr, Lovable, Replit, Bolt, Base44, FlutterFlow, and Deliverabl"
    assert_select "section[aria-labelledby='builder-comparison-heading'] table tbody tr", count: 9
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /After the first build.*Request a minor change for \$20 or a major change for \$100/m
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /Completed does not mean frozen.*keep changing after delivery.*no editor and no prompting/m
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /No tool to master.*No prompting.*No build status to guess/m
    assert_select "section[aria-labelledby='prototype-disclosure-heading']", text: /Important disclosure.*help put it live.*engineering handoff.*Render.*production-grade database.*Stripe.*email providers.*qualified engineer.*engineering team.*real users.*traffic.*payments.*security issues.*code.*dependencies.*outside attacks/mi
    assert_select "section[aria-labelledby='prototype-disclosure-heading'] article", count: 3
    assert_select "section[aria-labelledby='prototype-disclosure-heading'] a[href='#{terms_path}']", text: "Read the full Terms →"
    assert_operator response.body.index("prototype-disclosure-heading"), :<, response.body.index("builder-pricing-heading")
    assert_select "section[aria-labelledby='builder-pricing-heading']", text: /\$1,000.*per project, once/m
    assert_select "main.builder-preview", text: /generate implementation prompt/i, count: 0
    assert_select "a[href='#{root_path}']", text: "Back to current site"
    assert_select "footer", text: /prototypes intended for handoff.*qualified engineer.*engineering team.*real-user use/i
    assert_select "footer a[href='#{terms_path}']", text: "Terms"

    get root_url
    assert_response :success
    assert_select "h1", text: /From idea to done/
  end

  test "should get home" do
    get root_url
    assert_response :success
    assert_select "title", text: "deliverabl — Milestone tracking for your projects and clients"
    assert_select "h1", text: /From idea to done/
    assert_select "a[href='#{demo_dashboard_path}']", text: /Try the interactive demo/
    assert_select "[data-testid='interactive-demo-cta'].demo-cta-motion"
    assert_select "[data-testid='interactive-demo-cta'] .motion-safe\\:animate-ping", count: 0
    assert_select "body", text: /The project tracker for people who actually make things\./
    assert_select "body", text: /focused project tracker.*without turning the work into a project-management job/m
    assert_select "body", text: /So simple a kid could figure it out\. Powerful enough to finish serious work\./
    assert_select "section[aria-labelledby='independent-heading']", text: /Not VC-backed.*Not corporate software/m
    assert_select "section[aria-labelledby='independent-heading']", text: /independent company building focused tools/
    assert_select "section[aria-labelledby='independent-heading']", text: /shaped through real software projects and client work/
    assert_select "section[aria-labelledby='no-bloat-heading'].bg-orange-700.text-white"
    assert_select "section[aria-labelledby='no-bloat-heading'] [class*='text-orange-950']", count: 0
    assert_select "[data-testid='how-it-works'].bg-orange-700.text-white"
    assert_select "[data-testid='how-it-works'] [class*='text-orange-950']", count: 0
    assert_select "section[aria-labelledby='who-its-for-heading'] article", count: 4
    assert_select "section[aria-labelledby='who-its-for-heading'] h3", text: "Build an idea"
    assert_select "body", text: /rough SaaS idea, prototype, or weekend build/
    assert_select "section[aria-labelledby='who-its-for-heading'] h3", text: "Build together"
    assert_select "section[aria-labelledby='who-its-for-heading'] h3", text: "Ship client work"
    assert_select "section[aria-labelledby='who-its-for-heading'] h3", text: "Send a take-home"
    assert_select "section[aria-labelledby='who-its-for-heading'] article > span[aria-hidden='true']", count: 0
    assert_select ".studio-mode-grid article[data-project-kind='personal']", count: 1
    assert_select ".studio-mode-grid article[data-project-kind='coop']", count: 1
    assert_select ".studio-mode-grid article[data-project-kind='client']", count: 1
    assert_select ".studio-mode-grid article[data-project-kind='education']", count: 0
    assert_select ".studio-mode-grid article[data-project-kind='take-home']", count: 1
    assert_select "section[aria-labelledby='take-home-projects-heading']", text: /Create.*Send.*Track/m
    assert_select "section[aria-labelledby='student-projects-heading']", count: 0
    assert_select "section[aria-labelledby='idea-projects-heading']", text: /For MVPs and side projects.*Build an idea.*Shape it.*Build it.*Ship it/m
    assert_select "section[aria-labelledby='coop-projects-heading']", text: /For small teams and co-builders.*Build together/m
    assert_select "section[aria-labelledby='client-projects-heading']", text: /For freelancers and studios.*Ship client work/m
    assert_operator response.body.index("idea-projects-heading"), :<, response.body.index("take-home-projects-heading")
    assert_operator response.body.index("coop-projects-heading"), :<, response.body.index("take-home-projects-heading")
    assert_operator response.body.index("client-projects-heading"), :<, response.body.index("take-home-projects-heading")
    assert_select "section[aria-labelledby='people-heading']", count: 0
    assert_select "section[aria-labelledby='no-bloat-heading']", text: /project tracking software—not project management software/i
    assert_select "section[aria-labelledby='no-bloat-heading'] em.underline", text: "project tracking", count: 1
    assert_select "section[aria-labelledby='no-bloat-heading']", text: /Keep the finish line clear/
    assert_select "section[aria-labelledby='no-bloat-heading']", text: /Skip the management system/, count: 0
    assert_select "section[aria-labelledby='smart-help-heading']", text: /Smart help where it matters.*None of the bloat.*Upload your requirements.*Thoughtful automation/m
    assert_select "section[aria-labelledby='smart-help-heading'] a[href='#{new_user_registration_path}']", text: "Start your project →"
    assert_operator response.body.index("smart-help-heading"), :<, response.body.index("pricing-heading")
    assert_select "section[aria-labelledby='comparison-heading']", text: /Notion, Jira,.*or Deliverabl\?.*flexibility.*control.*direction/m
    assert_select "section[aria-labelledby='comparison-heading'] table caption", text: "Comparison of Deliverabl, Notion, and Jira"
    assert_select "section[aria-labelledby='comparison-heading'] table tbody tr", count: 11
    assert_select "section[aria-labelledby='comparison-heading'] .studio-comparison-choices article", count: 3
    assert_select "section[aria-labelledby='comparison-heading']", text: /Choose Notion.*Choose Jira.*Choose Deliverabl/m
    assert_operator response.body.index("smart-help-heading"), :<, response.body.index("comparison-heading")
    assert_operator response.body.index("comparison-heading"), :<, response.body.index("pricing-heading")
    assert_select "section[aria-labelledby='pricing-heading']", text: /One project fee.*Clear add-ons/m
    assert_select "section[aria-labelledby='tracking-not-management-heading']", text: /Project tracking.*not project management.*Milestones.*Update once/m
    assert_select "section[aria-labelledby='tracking-not-management-heading'] article", match: :first do
      assert_select "h3.text-stone-950", text: "Manage the organization around the work."
      assert_select "ul.text-lg", text: /Backlogs, sprints, capacity, dependencies/
    end
    assert_select "section[aria-labelledby='built-to-finish-heading']", count: 0
    assert_select "section[aria-labelledby='pricing-heading'] article", count: 1
    assert_select "section[aria-labelledby='pricing-heading']", text: /\$1,000.*per project, once/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Minor changes.*\$20 \/ fix/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Major changes.*\$100 \/ fix/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Stripe setup.*\$120/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Email setup.*\$120/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Deployment setup.*\$120/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /Setup package.*Save \$60.*\$300/m
    assert_select "section[aria-labelledby='pricing-heading']", text: /per month/, count: 0
    assert_select "section[aria-labelledby='pricing-heading']", text: /project fee/i
    assert_select "section[aria-labelledby='pricing-heading']", text: /free/i, count: 0
    assert_select "body", text: /\$1,000/
    assert_select "body", text: /client status page.*commenting when you want it/m
    assert_select "body", text: /Subscribe by email/
    assert_select "body", text: /invite collaborators or clients.*applicant pool/m
    assert_select "body", text: /public link/i, count: 0
    assert_select ".studio-product-chrome", count: 0
    assert_select "section[aria-label='Milestone progress tracker']", count: 1
    assert_select "section[aria-label='Milestone progress tracker'] [role='tablist'] > button", count: 3
    assert_select "section[aria-label='Milestone progress tracker'] button.client-tracker-current", count: 1
    assert_select "section[aria-label='Milestone progress tracker'] button.milestone-color-tab", count: 0
    assert_select "section[aria-label='Milestone progress tracker'] h2", text: "Xander is moving deliverabl.io forward."
    assert_select "section[aria-label='Milestone progress tracker'] [data-milestone-tracker-target='cue'].rounded-none", count: 3
    assert_select "section[aria-label='Milestone progress tracker']", text: /Live project tracker.*Core workflow.*Client tracker/m
    assert_select "section[aria-label='Milestone progress tracker'] li span.rounded-lg.border-2", minimum: 2
    assert_select "section.studio-hero[class~='lg:items-start']", count: 1
    assert_select "section[aria-labelledby='status-tax-heading']", count: 0
    assert_select "section[aria-labelledby='testimonials-heading'] figure", count: 6
    assert_select "section[aria-labelledby='email-updates-heading']", text: /Meaningful progress, when it matters/
    assert_select "section[aria-labelledby='email-updates-heading']", text: /deliverable checkboxes stay out of the inbox/i
    assert_select "[aria-label='Example project update email']", text: /Current milestone.*42% complete.*What changed/m
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Personal project", count: 1
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Designer", count: 1
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Client", count: 1
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Teacher", count: 0
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Hiring manager", count: 1
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Applicant", count: 1
    assert_select "section[aria-labelledby='testimonials-heading'] figure span", text: "Co-builder", count: 1
    assert_select "section[aria-labelledby='not-convinced-heading']", count: 0
    assert_select "section[aria-labelledby='support-heading']", count: 0
    assert_select "nav a[href='#{hire_path}']", count: 0
    assert_select "body", text: /Xander|Xander M\.|independent SaaS founder|workflow I wanted/, count: 0
    assert_select "[data-testid='how-it-works']", text: /idea, co-op, client, or take-home.*applicant pool/m
    assert_select "section[aria-labelledby='keep-tools-heading']", count: 0
    assert_select "section[aria-labelledby='testimonials-heading'] figcaption", text: /Elena M\./
    assert_select "section[aria-labelledby='testimonials-heading'] figcaption", text: /Sam R\..*Independent SaaS founder/m
    assert_select "body", text: /Collab/, count: 0
    assert_select "a[href='#{hire_path}']", text: "Explore Built by deliverabl →"
    assert_select "body", text: /Need software built, too\?.*deliverabl builds focused prototypes and MVPs for founders and teams\./m
    assert_select "body", text: /Rather have someone build your project/, count: 0
    assert_select "footer a[href='#{privacy_path}']", text: "Privacy Policy"
    assert_select "footer a[href='#{terms_path}']", text: "Terms"
    assert_select "footer", text: /prototypes intended for handoff.*qualified engineer.*engineering team.*real-user use/i
  end

  test "terms describe the prototype-only limitation" do
    get terms_url

    assert_response :success
    assert_select "title", text: "Terms of Use | deliverabl"
    assert_select "h1", text: "Terms of Use"
    assert_select "body", text: /Effective August 18, 2026/
    assert_select "section[aria-labelledby='terms-prototype-summary']", text: /Live does not mean production-ready.*All projects created by Deliverabl.*prototypes only.*hosting company.*production-grade database.*Stripe.*email providers.*qualified engineer.*engineering team/m
    assert_select "section[aria-labelledby='terms-prototype']", text: /does not provide production-ready software.*help publish.*Render.*production-grade database.*Stripe.*email providers.*does not claim.*real users.*real traffic.*real payments.*security issues.*code.*dependencies.*outside attacks.*sensitive data.*eventual handoff.*qualified engineer.*engineering team/m
    assert_select "section[aria-labelledby='terms-content']", text: /you own the original project code.*assigns those rights to you.*modify the code.*freelancer.*engineering team.*Deliverabl to continue building/mi
    assert_select "a[href='#{privacy_path}']", text: "Privacy Policy"
  end

  test "privacy policy describes current data and cookie practices" do
    get privacy_url

    assert_response :success
    assert_select "title", text: "Privacy Policy | deliverabl"
    assert_select "h1", text: "Privacy Policy"
    assert_select "body", text: /Effective August 13, 2026/
    assert_select "section[aria-labelledby='privacy-cookies']", text: /only first-party cookies.*Session and security cookies.*Demo workspace cookie/m
    assert_select "section[aria-labelledby='privacy-disclosure']", text: /does not sell personal information.*does not share personal information for cross-context behavioral advertising/m
    assert_select "a[href='mailto:privacy@deliverabl.io']", minimum: 1
  end

  test "hire page describes the kinds of projects deliverabl builds" do
    get hire_url

    assert_response :success
    assert_select "title", text: "Built by deliverabl"
    assert_select "h1", text: /You bring the problem\.\s+We’ll build the prototype\./
    assert_select "h2", text: "Smart prototypes that prove the idea"
    assert_select "h2", text: "API-powered MVPs"
    assert_select "h2", text: "Small SaaS tools and automations"
    assert_select "h2", text: "Built to prove the idea."
    assert_select "strong", text: "not production-ready"
    assert_select "body", text: /your own team or another development partner to take forward/
    assert_select "body", text: /Typical projects/, count: 0
  end

  test "hire page shows exactly four admin-managed featured project trackers" do
    projects = 4.times.map do |index|
      project = users(:admin).projects.create!(name: "Featured prototype #{index + 1}", client_name: "Prototype client", featured_on_hire: true)
      project.milestones.create!(name: "Prototype milestone", status: :current)
      project
    end

    get hire_url

    assert_response :success
    assert_select "section[aria-labelledby='featured-work-heading'] article", count: 4
    assert_select "section[aria-labelledby='featured-work-heading'] article > p:first-child", text: "Prototype client", count: 4
    projects.each { |project| assert_select "a[href='#{hire_project_path(project)}']", text: /View prototype tracker/ }
  end

  test "public portfolio only shows completed projects selected by their creator" do
    project = projects(:public_website)
    project.milestones.update_all(status: Milestone.statuses.fetch("completed"), completed_at: Time.current)
    project.milestones.each { |milestone| milestone.milestone_items.update_all(completed: true) }
    project.update!(show_on_portfolio: true)

    get portfolio_url(project.creator.username)

    assert_response :success
    assert_select "h1", project.creator.display_name
    assert_select "h2", project.name
    assert_select "section[aria-label='Milestone progress tracker']"
    assert_select "form", count: 0
  end

  test "unknown and private profiles use the standard not found page" do
    get portfolio_url("nobody_here")
    assert_response :not_found

    users(:one).update!(profile_private: true)
    get portfolio_url(users(:one).username)
    assert_response :not_found
  end


  test "Chrome DevTools probe receives an empty successful response" do
    get "/.well-known/appspecific/com.chrome.devtools.json"

    assert_response :no_content
  end
end
