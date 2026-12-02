# Something planned for a day: a recipe (its photo and name, a link to it, and how many times it's cooked) or a note (just words,
# on a sticky-note tile), with a way to take it off the day. Once a recipe's day is over it counts as cooked, with a way to say it wasn't.
class Components::PlannedMealTile < Components::Base
  def initialize(meal:)
    @meal = meal
  end

  def view_template
    div(class: "group relative flex items-center gap-3 rounded-lg lg:flex-col lg:items-stretch lg:gap-2") do
      @meal.note? ? note : recipe
      ButtonTo(action: planned_meal_path(@meal), method: :delete, variant: :ghost, size: :sm, button_class: "absolute right-0 top-0 z-10 size-8 p-0 text-muted-foreground lg:bg-card/80",
               button_attrs: { aria: { label: "Remove #{@meal.name} from #{@meal.date.strftime('%A')}" } }) { Icon(:x, class: "size-4") }
    end
  end

  private
    def recipe
      recipe = @meal.recipe
      div(class: "size-14 shrink-0 overflow-hidden rounded-lg lg:size-auto") { RecipeImage(recipe:, class: "h-full") }
      div(class: "min-w-0 flex-1 pr-8 lg:pr-0") do
        TextLink(href: recipe_path(recipe), class: [ "line-clamp-2 text-sm font-medium after:absolute after:inset-0", (@meal.skipped? ? "text-muted-foreground line-through" : "") ]) { recipe.name }
        details
        made_it if @meal.over?
      end
    end

    # Days that are over count as cooked. One tap says otherwise, and another takes that back.
    def made_it
      skip = !@meal.skipped?
      ButtonTo(action: planned_meal_path(@meal), method: :patch, params: { "planned_meal[skipped]" => skip }, variant: :link, size: :sm,
               button_class: "relative z-10 h-auto p-0 text-xs text-muted-foreground") { skip ? "Didn't make it" : "Skipped · Made it after all" }
    end

    # Words only: no photo, a sticky-note look, and the pencil to say it isn't a recipe.
    def note
      div(class: "relative flex min-h-14 w-full min-w-0 flex-1 items-center gap-3 rounded-lg bg-brand-3/20 py-2 pl-3 pr-9 lg:min-h-0 lg:items-start lg:px-3 lg:pb-3 lg:pt-8") do
        Icon(:pencil, class: "size-4 shrink-0 text-brand-3 lg:absolute lg:left-3 lg:top-2.5")
        Text(as: "span", size: "2", weight: "medium", class: "line-clamp-3 break-words") { @meal.title }
      end
    end

    def details
      return unless @meal.multiplier > 1 || @meal.recipe.total_time.positive?

      div(class: "mt-0.5 flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground") do
        span(class: "font-medium text-brand-2") { "×#{@meal.multiplier}" } if @meal.multiplier > 1
        span { "#{@meal.recipe.total_time} min" } if @meal.recipe.total_time.positive?
      end
    end
end
