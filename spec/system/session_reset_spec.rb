RSpec.describe "Capybara のセッションの片付け", type: :system do
  it "reset_sessions! はログインの cookie と localStorage・sessionStorage を次の例に残さない" do
    sign_in
    page.execute_script("localStorage.setItem('leftover', '1'); sessionStorage.setItem('leftover', '1')")

    Capybara.reset_sessions!

    visit root_path
    expect(page).to have_current_path(new_session_path)
    expect(page.evaluate_script("[localStorage.getItem('leftover'), sessionStorage.getItem('leftover')]")).to eq([ nil, nil ])
  end
end
