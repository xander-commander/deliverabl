require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "home links to the public showcase throughout marketing" do
    get root_url

    assert_select "a[href='#{showcase_path}']", count: 3
    assert_select "a[href='#{showcase_path}']", text: /Watch demos/
    assert_select "a[href='#{showcase_path}']", text: "Watch demos of real builds →"
  end

  test "showcase displays only published videos in configured order" do
    later = ShowcaseVideo.create!(title: "Later build", description: "Second published build.", youtube_url: "https://youtu.be/dQw4w9WgXcQ", published: true, position: 2)
    first = ShowcaseVideo.create!(title: "First build", description: "First published build.", youtube_url: "https://www.youtube.com/watch?v=9bZkp7q19f0", published: true, position: 1)
    ShowcaseVideo.create!(title: "Private build", description: "Not ready yet.", youtube_url: "https://youtu.be/3JZ_D3ELwOQ", published: false, position: 0)

    get showcase_url

    assert_response :success
    assert_select "h1", text: "See what Deliverabl can build."
    assert_select "article", count: 2
    assert_select "iframe[src='#{first.embed_url}']"
    assert_select "iframe[src='#{later.embed_url}']"
    assert_not_includes response.body, "Private build"
    assert_operator response.body.index("First build"), :<, response.body.index("Later build")
  end

  test "showcase has an intentional empty state" do
    get showcase_url

    assert_response :success
    assert_select "h3", "The showcase is being prepared."
  end

  test "home presents deliverabl as a no-code app builder" do
    get root_url

    assert_response :success
    assert_select "title", text: "deliverabl — The no-prompt no-code app builder"
    assert_select "main.marketing-home"
    assert_select "main.marketing-home > section", minimum: 16
    assert_select "h1", text: /From idea to done.*Nothing in the way/m
    assert_select "body", text: /A no-code, no-prompt app builder/i
    assert_select ".studio-kicker em.underline", text: "app builder."
    assert_select "main.marketing-home", text: /No code\..*No prompts\..*Describe what you want, and Deliverabl builds it\..*The premier prototyping software on the web\./m
    assert_select ".studio-hero span.-rotate-1.bg-\\[\\#3157E7\\]", text: "No prompts."
    assert_select ".studio-hero span.text-4xl.sm\\:text-6xl", text: "No code."
    assert_select "[data-testid='tracker-build-callout']", text: /Sit back and track the project while it’s being built\./
    assert_select "[data-testid='tracker-build-callout'].grid"
    assert_select "[data-testid='tracker-build-callout'] p.text-xl.sm\\:text-2xl.lg\\:text-3xl"
    assert_select "[data-testid='tracker-build-callout'].mt-16.sm\\:mt-20"
    assert_select "[data-testid='tracker-build-callout'] svg.h-40.w-full.-translate-x-\\[31\\%\\].sm\\:h-52.lg\\:h-64"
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
    assert_select "section[aria-labelledby='connections-heading']", text: /Optional prototype setup.*can be added to your project.*Payments.*Email.*API integration.*Data.*hosting.*Custom domain connection/m
    assert_select "section[aria-label='Step progress tracker']", text: /Deliverabl is moving your project forward/m
    assert_select "section[aria-labelledby='status-heading']", text: /window into the automated build.*not a client portal/m
    assert_select "section[aria-labelledby='ownership-heading']", text: /You own the code.*You choose what happens next.*keep coding.*freelancer.*engineering team.*continue building with Deliverabl.*repository.*accounts.*data/mi
    assert_select "section[aria-labelledby='ownership-heading'] li", count: 3
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /Bubble.*Glide.*Softr.*Lovable.*Replit.*Bolt\.new.*Base44.*FlutterFlow.*Deliverabl/m
    assert_select "section[aria-labelledby='builder-comparison-heading'] table caption", text: "Comparison of Bubble, Glide, Softr, Lovable, Replit, Bolt, Base44, FlutterFlow, and Deliverabl"
    assert_select "section[aria-labelledby='builder-comparison-heading'] table tbody tr", count: 9
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /After the first build.*same guided process.*no prompting required.*same guided, no-prompt process handles the next change/m
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /Completed does not mean frozen.*keep changing after delivery.*no editor and no prompting/m
    assert_select "section[aria-labelledby='builder-comparison-heading']", text: /No tool to master.*No prompting.*No build status to guess/m
    assert_select "section[aria-labelledby='prototype-disclosure-heading']", text: /Important disclosure.*help put it live.*engineering handoff.*Render.*Stripe.*email providers.*custom domain.*domain you already own.*API integrations.*qualified engineer.*engineering team.*real users.*traffic.*payments.*security issues.*code.*dependencies.*outside attacks/mi
    assert_select "section[aria-labelledby='prototype-disclosure-heading'] article", count: 3
    assert_select "section[aria-labelledby='prototype-disclosure-heading'] a[href='#{terms_path}']", text: "Read the full Terms →"
    assert_operator response.body.index("prototype-disclosure-heading"), :<, response.body.index("builder-pricing-heading")
    assert_select "section[aria-labelledby='builder-pricing-heading']", text: /Prices are subject to change.*\$1,000.*per project, once/m
    assert_select "main.marketing-home", text: /generate implementation prompt/i, count: 0
    assert_select "a[href='#{root_path}'][aria-label='deliverabl home']"
    assert_select "footer", text: /prototypes intended for handoff.*qualified engineer.*engineering team.*real-user use/i
    assert_select "footer a[href='#{terms_path}']", text: "Terms"

    get root_url
    assert_response :success
    assert_select "h1", text: /From idea to done/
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
    assert_select "section[aria-labelledby='privacy-cookies']", text: /only first-party cookies.*Session and security cookies/m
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
