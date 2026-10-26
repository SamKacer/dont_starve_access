def example_prism_usage():
    import prism

    context = prism.Context()
    backend = context.create(prism.BackendId.NVDA)
    backend.output("hello from prism")


def main():
    print("Hello from speechservice!")


if __name__ == "__main__":
    main()
